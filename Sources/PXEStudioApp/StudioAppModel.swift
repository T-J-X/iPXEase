import AppKit
import Foundation
import Observation
import Security
import PXECore
import PXEServiceKit
import ServiceManagement
import UniformTypeIdentifiers

enum StudioDestination: String, CaseIterable, Identifiable {
    case overview
    case images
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
        case .profiles: "Boot Profiles"
        case .devices: "Devices & Sessions"
        case .network: "Network & Services"
        case .activity: "Activity"
        case .diagnostics: "Diagnostics"
        }
    }

    var symbol: String {
        switch self {
        case .overview: "circle.grid.cross.fill"
        case .images: "square.stack.3d.up.fill"
        case .profiles: "list.bullet.rectangle.portrait.fill"
        case .devices: "laptopcomputer.and.arrow.down"
        case .network: "point.3.connected.trianglepath.dotted"
        case .activity: "waveform.path.ecg.rectangle.fill"
        case .diagnostics: "stethoscope"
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
    private let helperRegistration = HelperServiceRegistration()
    @ObservationIgnored private var heartbeatTask: Task<Void, Never>?
    @ObservationIgnored private var importTask: Task<Void, Never>?
    @ObservationIgnored private var diagnosticsConfigurationFingerprint: String?
    @ObservationIgnored private var heartbeatFailureCount = 0
    @ObservationIgnored private var isReconcilingSnapshot = false

    private static let helperDiagnosticID = "helper"
    private static let routerDiagnosticID = "router-dhcp"
    private static let fullPreflightDiagnosticPrefix = "fullPreflight-"

    var snapshot: StudioSnapshot
    var destination: StudioDestination = .overview {
        didSet {
            if destination == .devices, snapshot.sessions.isEmpty {
                isInspectorPresented = false
            }
        }
    }
    var selectedImageIDs: Set<UUID> = []
    var selectedSessionID: UUID?
    var selectedProfileID: UUID?
    var isInspectorPresented: Bool {
        didSet {
            UserDefaults.standard.set(isInspectorPresented, forKey: "PXEStudio.isInspectorPresented")
        }
    }
    var isPerformingCommand = false
    var isImporting = false
    var isShowingImporter = false
    var isShowingOnboarding = false
    var isScanningLibrarySource = false
    var presentedError: String?
    var lastCommandLabel: String?
    var helperStatus: HelperRegistrationStatus = .notFound
    var librarySources: [StudioLibrarySource] = []
    var discoveredLibraryImages: [StudioDiscoveredLibraryImage] = []
    var librarySourceFailure: StudioLibrarySourceFailure?
    var librarySourcesAreStale = false
    var libraryTaxonomy = StudioLibraryTaxonomy.empty
    var isRefreshingLibraryTaxonomy = false
    var isShowingBulkOrganizer = false
    var bulkImageMetadataResult: PXECore.ImageMetadataBulkResult?
    var imageRemovalPreflight: StudioImageRemovalPreflight?
    var isRefreshingLibrarySources = false
    var recipePackListing = PXECore.RecipePackListing()
    var isRefreshingRecipePacks = false
    var recipePackFailure: String?
    var downloadListing = PXECore.DownloadListing()
    var isRefreshingDownloads = false
    var downloadFailure: String?
    var isClaimingManagementOwner = false
    var hasManagementOwner = false

    var availableInterfaces: [StudioNetworkInterface]
    var interfaceName: String {
        didSet { if interfaceName != oldValue { invalidateConfigurationDiagnostics() } }
    }
    var serverAddress: String {
        didSet { if serverAddress != oldValue { invalidateConfigurationDiagnostics() } }
    }
    var httpPort = 8080 {
        didSet { if httpPort != oldValue { invalidateConfigurationDiagnostics() } }
    }
    var proxyModeOnly = true
    var showMenuBarItem = true
    var libraryLocation = "/Library/Application Support/PXE Studio/Library"

    init(service: any StudioServiceFacade = StudioServiceEnvironment.makeDefault()) {
        let interfaces = StudioNetworkInterfaceDiscovery.activeWiredInterfaces()
        let selectedInterface = interfaces.first
        let initialSnapshot = service.initialSnapshot
        let initialInterfaceName = selectedInterface?.name ?? ""
        let initialServerAddress = selectedInterface?.address ?? ""
        availableInterfaces = interfaces
        interfaceName = initialInterfaceName
        serverAddress = initialServerAddress
        self.service = service
        snapshot = initialSnapshot
        let inspectorPreference = UserDefaults.standard.object(forKey: "PXEStudio.isInspectorPresented") as? Bool
        isInspectorPresented = inspectorPreference ?? true
        selectedImageIDs = Set(initialSnapshot.images.first.map { [$0.id] } ?? [])
        selectedSessionID = initialSnapshot.sessions.first?.id
        selectedProfileID = initialSnapshot.profiles.first?.id
        helperStatus = helperRegistration.status
    }

    var serviceModeDescription: String { service.modeDescription }
    var usesPrivilegedService: Bool { service.requiresEnabledHelper }
    var canEditProfiles: Bool { service.supportsProfileEditing }
    var canReorderProfiles: Bool { service.supportsProfileEditing }
    var isOnline: Bool { snapshot.phase == .online }
    var shouldOfferServerStop: Bool { snapshot.phase != .offline }
    var serverToggleTitle: String { shouldOfferServerStop ? "Stop Server" : "Start Server" }
    var serverToggleHelp: String {
        if isImporting { return "Wait for the current image import to finish" }
        if isPerformingCommand { return lastCommandLabel ?? "PXE Studio is completing a server command" }
        if shouldOfferServerStop { return "Stop PXE services and close temporary shares" }
        if interfaceName.isEmpty || serverAddress.isEmpty { return "Connect and select an active wired IPv4 interface" }
        if service.requiresEnabledHelper && helperStatus != .enabled {
            return "Register and approve the privileged helper before starting services"
        }
        return "Run preflight checks and start PXE services"
    }
    var canToggleServer: Bool {
        guard !isPerformingCommand, !isImporting else { return false }
        if shouldOfferServerStop { return true }
        return !interfaceName.isEmpty
            && !serverAddress.isEmpty
            && (!service.requiresEnabledHelper || helperStatus == .enabled)
    }
    var selectedImageID: UUID? {
        get { selectedImageIDs.first }
        set { selectedImageIDs = Set(newValue.map { [$0] } ?? []) }
    }
    var selectedImages: [StudioBootImage] { snapshot.images.filter { selectedImageIDs.contains($0.id) } }
    var selectedImage: StudioBootImage? { selectedImages.count == 1 ? selectedImages.first : nil }
    var pendingRemovalImage: StudioBootImage? {
        guard let preflightImageID = imageRemovalPreflight?.imageID else { return nil }
        return snapshot.images.first { $0.id == preflightImageID }
    }
    var selectedSession: StudioClientSession? { snapshot.sessions.first { $0.id == selectedSessionID } }
    var selectedProfile: StudioBootProfile? { snapshot.profiles.first { $0.id == selectedProfileID } }
    var canPresentInspector: Bool { destination != .devices || !snapshot.sessions.isEmpty }
    var readyImageCount: Int { snapshot.images.filter { $0.readiness == .ready }.count }
    var sortedDiscoveredLibraryImages: [StudioDiscoveredLibraryImage] {
        discoveredLibraryImages.sorted { lhs, rhs in
            lhs.sourceName.localizedCaseInsensitiveCompare(rhs.sourceName) == .orderedAscending
                || (lhs.sourceName == rhs.sourceName && lhs.discoveredAt > rhs.discoveredAt)
        }
    }
    var canRunManualScan: Bool { usesPrivilegedService ? hasManagementOwner : true }
    var activeWorkCount: Int? {
        guard let authoritative = snapshot.authoritativeActiveWorkCount else { return nil }
        return max(authoritative, snapshot.activeSessionCount ?? 0) + (isImporting ? 1 : 0)
    }
    var activeWorkCountText: String {
        activeWorkCount.map(String.init) ?? "Unavailable"
    }
    var activeWorkMayExist: Bool {
        if let activeWorkCount { return activeWorkCount > 0 }
        return snapshot.phase != .offline || isImporting
    }
    var canCompleteNetworkOnboarding: Bool {
        guard !interfaceName.isEmpty, !serverAddress.isEmpty else { return false }
        guard usesPrivilegedService else { return true }
        guard helperStatus == .enabled,
              diagnosticsConfigurationFingerprint == currentConfiguration.fingerprint,
              !snapshot.diagnostics.contains(where: { $0.status == .failed }) else { return false }
        return snapshot.diagnostics.contains {
            StudioAppModel.normalizedDiagnosticID($0.id) == Self.routerDiagnosticID && $0.status == .passed
        }
    }

    var helperStatusTitle: String {
        switch helperStatus {
        case .enabled: "Enabled"
        case .requiresApproval: "Approval required"
        case .notRegistered: "Not registered"
        case .notFound: "Unavailable in this build"
        }
    }

    var canRegisterHelper: Bool { helperStatus == .notRegistered }
    var canUnregisterHelper: Bool {
        helperStatus == .enabled
            && snapshot.phase == .offline
            && activeWorkCount == 0
            && !isImporting
            && !isPerformingCommand
    }

    func toggleServer() {
        let shouldStop = shouldOfferServerStop
        if !shouldStop { refreshNetworkInterfaces() }
        guard canToggleServer else { return }
        if shouldStop {
            let alert = NSAlert()
            alert.messageText = activeWorkMayExist ? "Stop active or unobserved PXE work?" : "Stop the PXE server?"
            alert.informativeText = activeWorkMayExist
                ? "Active client sessions will be interrupted and temporary Windows shares will be removed."
                : "Connected clients may be booting even when transfer telemetry is unavailable. PXE services and temporary shares will be stopped."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Stop Server")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }
        isPerformingCommand = true
        lastCommandLabel = shouldStop ? "Stopping services…" : "Starting services…"

        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                if shouldStop {
                    snapshot.phase = .stopping
                    snapshot = try await service.stop()
                } else {
                    heartbeatFailureCount = 0
                    snapshot.phase = .starting
                    snapshot = try await service.start(
                        configuration: currentConfiguration
                    )
                }
            } catch {
                snapshot.markConnectionStale(at: Date())
                presentedError = error.localizedDescription
            }
        }
    }

    func handleImportResult(_ result: Result<[URL], any Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            importImage(at: url)
        case .failure(let error):
            presentedError = error.localizedDescription
        }
    }

    func importImage(at url: URL) {
        guard !isImporting else { return }
        isImporting = true
        destination = .images
        let hasScopedAccess = url.startAccessingSecurityScopedResource()

        importTask = Task {
            defer {
                if hasScopedAccess { url.stopAccessingSecurityScopedResource() }
                isImporting = false
                importTask = nil
            }
            do {
                snapshot = try await service.importImage(from: url)
                selectedImageIDs = Set(snapshot.images.first.map { [$0.id] } ?? [])
            } catch is CancellationError {
                // User-requested cancellation is a terminal operation outcome,
                // not an alert-worthy import failure.
            } catch {
                presentedError = mapServiceError(error, action: "import image")
            }
        }
    }

    func cancelImport() {
        importTask?.cancel()
    }

    func prepareImageRemoval() {
        guard selectedImageIDs.count == 1, let selectedImage else { return }
        prepareImageRemoval(for: selectedImage.id)
    }

    func prepareImageRemoval(for imageID: UUID) {
        guard !isPerformingCommand else { return }
        selectedImageIDs = [imageID]
        imageRemovalPreflight = nil
        isPerformingCommand = true
        Task {
            defer { isPerformingCommand = false }
            do {
                imageRemovalPreflight = try await service.preflightImageRemoval(imageID: imageID)
            } catch {
                presentedError = mapServiceError(error, action: "prepare image removal")
                imageRemovalPreflight = nil
            }
        }
    }

    func executeImageRemoval() {
        guard let preflight = imageRemovalPreflight else {
            presentedError = "Prepare image removal first."
            return
        }
        guard preflight.canExecute else {
            presentedError = "Image removal was blocked: \(preflight.blockers.joined(separator: ", "))"
            return
        }
        guard !isPerformingCommand else { return }
        isPerformingCommand = true
        Task {
            defer {
                isPerformingCommand = false
                imageRemovalPreflight = nil
            }
            do {
                snapshot = try await service.executeImageRemoval(preflight)
                selectedImageIDs = Set(snapshot.images.first.map { [$0.id] } ?? [])
                await refreshLibrarySources()
            } catch {
                presentedError = mapServiceError(error, action: "remove image")
            }
        }
    }

    func cancelImageRemoval() {
        imageRemovalPreflight = nil
    }

    func removeSelectedImage() {
        guard selectedImage != nil else { return }
        prepareImageRemoval()
    }

    func refreshLibrarySources() async {
        guard !isRefreshingLibrarySources else { return }
        isRefreshingLibrarySources = true
        defer { isRefreshingLibrarySources = false }
        do {
            let listing = try await service.listLibrarySources()
            applyLibrarySourceListing(listing)
        } catch {
            recordLibrarySourceFailure(error, phase: .listing)
        }
    }

    func refreshLibrarySources() {
        Task { await refreshLibrarySources() }
    }

    func refreshRecipePacks() async {
        guard !isRefreshingRecipePacks else { return }
        isRefreshingRecipePacks = true
        defer { isRefreshingRecipePacks = false }
        do {
            recipePackListing = try await service.listRecipePacks()
            recipePackFailure = nil
        } catch {
            recipePackFailure = mapServiceError(error, action: "load recipe packs")
        }
    }

    func refreshRecipePacks() {
        Task { await refreshRecipePacks() }
    }

    func refreshDownloads() async {
        guard !isRefreshingDownloads else { return }
        isRefreshingDownloads = true
        defer { isRefreshingDownloads = false }
        do {
            downloadListing = try await service.listDownloads()
            downloadFailure = nil
        } catch {
            downloadFailure = mapServiceError(error, action: "load official downloads")
        }
    }

    func refreshDownloads() {
        Task { await refreshDownloads() }
    }

    func createDownload(
        provider: DownloadProviderManifest,
        artifact: DownloadProviderArtifact,
        automaticallyImport: Bool
    ) {
        guard !isPerformingCommand else { return }
        isPerformingCommand = true
        lastCommandLabel = automaticallyImport ? "Queueing verified download and import…" : "Queueing verified download…"
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                let result = try await service.createDownloadJob(.init(
                    providerID: provider.providerID,
                    providerVersion: provider.version,
                    artifactID: artifact.id,
                    destinationMode: automaticallyImport ? .managedLibrary : .downloadOnly,
                    automaticallyImport: automaticallyImport,
                    expectedRevision: downloadListing.revision
                ))
                downloadListing = result.listing
                downloadFailure = nil
            } catch {
                presentedError = mapServiceError(error, action: "queue the official download")
            }
        }
    }

    func controlDownload(
        _ job: DownloadJob,
        action: DownloadJobControlAction,
        keepReusablePartial: Bool = false
    ) {
        guard !isPerformingCommand else { return }
        isPerformingCommand = true
        lastCommandLabel = "Updating download…"
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                let result = try await service.controlDownloadJob(.init(
                    jobID: job.id,
                    action: action,
                    keepReusablePartial: keepReusablePartial,
                    expectedRevision: downloadListing.revision
                ))
                downloadListing = result.listing
                downloadFailure = nil
            } catch {
                presentedError = mapServiceError(error, action: "update the download")
            }
        }
    }

    func installRecipePack(from url: URL, activateAfterInstall: Bool = true) {
        guard !isPerformingCommand else { return }
        isPerformingCommand = true
        lastCommandLabel = "Verifying recipe pack…"
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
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
                presentedError = mapServiceError(error, action: "install the recipe pack")
            }
        }
    }

    func activateRecipePack(_ record: RecipePackRecord) {
        performRecipePackMutation(action: "activate the recipe pack") {
            try await self.service.activateRecipePack(.init(
                packID: record.packID,
                version: record.version,
                expectedRevision: self.recipePackListing.revision
            ))
        }
    }

    func rollbackRecipePack() {
        performRecipePackMutation(action: "roll back the recipe pack") {
            try await self.service.rollbackRecipePack(.init(
                expectedRevision: self.recipePackListing.revision
            ))
        }
    }

    func removeRecipePack(_ record: RecipePackRecord) {
        performRecipePackMutation(action: "remove the recipe pack") {
            try await self.service.removeRecipePack(.init(
                packID: record.packID,
                version: record.version,
                expectedRevision: self.recipePackListing.revision
            ))
        }
    }

    private func performRecipePackMutation(
        action: String,
        operation: @escaping @MainActor () async throws -> RecipePackMutationResult
    ) {
        guard !isPerformingCommand else { return }
        isPerformingCommand = true
        lastCommandLabel = action.prefix(1).uppercased() + action.dropFirst() + "…"
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                applyRecipePackMutation(try await operation())
            } catch {
                presentedError = mapServiceError(error, action: action)
            }
        }
    }

    private func applyRecipePackMutation(_ result: RecipePackMutationResult) {
        recipePackListing = result.listing
        if !result.demotedImageIDs.isEmpty {
            Task {
                if let refreshed = try? await service.refreshSnapshot() {
                    snapshot = refreshed
                }
            }
        }
    }

    func refreshLibraryTaxonomy() async {
        guard !isRefreshingLibraryTaxonomy else { return }
        isRefreshingLibraryTaxonomy = true
        defer { isRefreshingLibraryTaxonomy = false }
        do {
            libraryTaxonomy = try await service.listLibraryTaxonomy()
        } catch {
            presentedError = mapServiceError(error, action: "load library categories and tags")
        }
    }

    func refreshLibraryTaxonomy() {
        Task { await refreshLibraryTaxonomy() }
    }

    func claimManagementOwner() {
        guard usesPrivilegedService, !isClaimingManagementOwner else { return }
        if helperStatus != .enabled {
            presentedError = "Register and approve the privileged helper before claiming the management owner."
            return
        }
        isClaimingManagementOwner = true
        isPerformingCommand = true
        Task {
            defer {
                isClaimingManagementOwner = false
                isPerformingCommand = false
            }
            do {
                let proof = try makeManagementOwnerProof()
                try await service.claimManagementOwner(proof: proof)
                hasManagementOwner = true
            } catch {
                hasManagementOwner = false
                presentedError = mapServiceError(error, action: "claim management owner")
            }
        }
    }

    func upsertLibrarySource(from folderURL: URL, replacing existingID: UUID? = nil) {
        guard !isPerformingCommand else { return }
        guard let bookmark = try? folderURL.bookmarkData(
            options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
            includingResourceValuesForKeys: [.volumeIdentifierKey],
            relativeTo: nil
        ) else {
            presentedError = "Could not create a security-scoped folder grant."
            return
        }
        let source = source(from: folderURL, bookmark: bookmark, existingID: existingID)
        isPerformingCommand = true
        Task {
            defer { isPerformingCommand = false }
            do {
                let listing = try await service.upsertLibrarySource(source)
                applyLibrarySourceListing(listing)
            } catch {
                recordLibrarySourceFailure(error, phase: .saving, sourceID: source.id)
            }
        }
    }

    func removeLibrarySource(_ sourceID: UUID) {
        guard !isPerformingCommand,
              let source = librarySources.first(where: { $0.id == sourceID }) else { return }
        isPerformingCommand = true
        Task {
            defer { isPerformingCommand = false }
            do {
                let listing = try await service.removeLibrarySource(source)
                applyLibrarySourceListing(listing)
            } catch {
                recordLibrarySourceFailure(error, phase: .removing, sourceID: sourceID)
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

    private func updateLibrarySource(
        _ sourceID: UUID,
        mutation: (inout StudioLibrarySource) -> Void
    ) {
        guard !isPerformingCommand,
              var source = librarySources.first(where: { $0.id == sourceID }) else { return }
        mutation(&source)
        isPerformingCommand = true
        Task {
            defer { isPerformingCommand = false }
            do {
                applyLibrarySourceListing(try await service.upsertLibrarySource(source))
            } catch {
                recordLibrarySourceFailure(error, phase: .saving, sourceID: sourceID)
            }
        }
    }

    func scanLibrarySource(_ sourceID: UUID) {
        guard !isPerformingCommand, canRunManualScan else {
            presentedError = "Claim a management owner before scanning library sources."
            return
        }
        guard let source = librarySources.first(where: { $0.id == sourceID }), source.isEnabled else { return }
        isScanningLibrarySource = true
        isPerformingCommand = true
        Task {
            defer {
                isScanningLibrarySource = false
                isPerformingCommand = false
            }
            do {
                let scanner = LibrarySourceScanner()
                let result = try await scanner.scan(source.asCore())
                let listing = try await service.commitLibrarySourceScan(result)
                applyLibrarySourceListing(listing)
                if result.outcome != .completed {
                    recordLibrarySourceScanFailure(result)
                }
            } catch {
                recordLibrarySourceFailure(error, phase: .scanning, sourceID: sourceID)
            }
        }
    }

    func runDiagnostics() {
        if !isOnline { refreshNetworkInterfaces() }
        guard !isPerformingCommand else { return }
        let configuration = currentConfiguration
        isPerformingCommand = true
        Task {
            defer { isPerformingCommand = false }
            do {
                snapshot.diagnostics = snapshot.diagnostics.map { check in
                    var running = check
                    running.status = .running
                    return running
                }
                let result = try await service.runDiagnostics(configuration: configuration)
                guard configuration == currentConfiguration else {
                    invalidateConfigurationDiagnostics()
                    return
                }
                snapshot = result
                diagnosticsConfigurationFingerprint = configuration.fingerprint
            } catch {
                presentedError = error.localizedDescription
            }
        }
    }

    private func source(from folderURL: URL, bookmark: Data, existingID: UUID?) -> StudioLibrarySource {
        let values = try? folderURL.resourceValues(forKeys: [.volumeIdentifierKey])
        let sourceName = folderURL.lastPathComponent.isEmpty ? folderURL.path : folderURL.lastPathComponent
        let prior = existingID.flatMap { id in librarySources.first(where: { $0.id == id }) }
        return StudioLibrarySource(
            id: prior?.id ?? UUID(),
            name: sourceName,
            isEnabled: true,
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
            revision: prior?.revision ?? 1
        )
    }

    private func applyLibrarySourceListing(_ listing: StudioLibrarySourceListing) {
        librarySources = listing.sources
        discoveredLibraryImages = listing.discoveredImages
        librarySourceFailure = nil
        librarySourcesAreStale = false
    }

    func saveImageCategory(_ category: PXECore.ImageCategory) {
        guard !isPerformingCommand else { return }
        isPerformingCommand = true
        lastCommandLabel = "Saving image category…"
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                libraryTaxonomy = try await service.upsertImageCategory(category)
            } catch {
                presentedError = mapServiceError(error, action: "save the image category")
            }
        }
    }

    func deleteImageCategory(_ id: UUID) {
        guard !isPerformingCommand else { return }
        isPerformingCommand = true
        lastCommandLabel = "Removing image category…"
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                libraryTaxonomy = try await service.removeImageCategory(id)
            } catch {
                presentedError = mapServiceError(error, action: "remove the image category")
            }
        }
    }

    func saveImageTag(_ tag: PXECore.ImageTag) {
        guard !isPerformingCommand else { return }
        isPerformingCommand = true
        lastCommandLabel = "Saving image tag…"
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                libraryTaxonomy = try await service.upsertImageTag(tag)
            } catch {
                presentedError = mapServiceError(error, action: "save the image tag")
            }
        }
    }

    func deleteImageTag(_ id: UUID) {
        guard !isPerformingCommand else { return }
        isPerformingCommand = true
        lastCommandLabel = "Removing image tag…"
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                libraryTaxonomy = try await service.removeImageTag(id)
            } catch {
                presentedError = mapServiceError(error, action: "remove the image tag")
            }
        }
    }

    func applyImageMetadataBulk(_ request: PXECore.ImageMetadataBulkRequest) {
        guard !isPerformingCommand else { return }
        isPerformingCommand = true
        lastCommandLabel = "Organizing selected images…"
        bulkImageMetadataResult = nil
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                bulkImageMetadataResult = try await service.applyImageMetadataBulk(request)
                libraryTaxonomy = try await service.listLibraryTaxonomy()
                let visibleIDs = Set(snapshot.images.map(\.id))
                selectedImageIDs.formIntersection(visibleIDs)
            } catch {
                presentedError = mapServiceError(error, action: "organize selected images")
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
        sourceID: UUID? = nil
    ) {
        let action = librarySourceAction(for: phase)
        let message = "Could not \(action): \(mapServiceError(error, action: action))"
        let recovery: String
        if usesPrivilegedService && helperStatus != .enabled {
            recovery = "Register and approve the privileged helper, then retry."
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
        librarySourcesAreStale = true
        presentedError = "\(message) \(recovery)"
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
        librarySourcesAreStale = true
        presentedError = "\(message) \(recovery)"
    }

    private func librarySourceAction(for phase: StudioLibrarySourceFailurePhase) -> String {
        switch phase {
        case .listing: "load library sources"
        case .saving: "save source"
        case .removing: "remove source"
        case .scanning: "scan source"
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

    private func makeManagementOwnerProof() throws -> Data {
        var authorization: AuthorizationRef?
        let createStatus = AuthorizationCreate(nil, nil, [], &authorization)
        guard createStatus == errAuthorizationSuccess, let authorization else {
            throw ServiceError.invalidConfiguration("The administrator authorization context is unavailable.")
        }
        defer { AuthorizationFree(authorization, []) }

        let rightName = AuthorizationServicesManagementVerifier.rightName
        let copyStatus = rightName.withCString { name in
            var item = AuthorizationItem(name: name, valueLength: 0, value: nil, flags: 0)
            return withUnsafeMutablePointer(to: &item) { itemPointer in
                var rights = AuthorizationRights(count: 1, items: itemPointer)
                return AuthorizationCopyRights(
                    authorization,
                    &rights,
                    nil,
                    [.interactionAllowed, .extendRights],
                    nil
                )
            }
        }
        guard copyStatus == errAuthorizationSuccess else {
            throw ServiceError.invalidConfiguration("Administrator authorization is required to establish the management owner.")
        }

        var externalForm = AuthorizationExternalForm()
        let makeStatus = AuthorizationMakeExternalForm(authorization, &externalForm)
        guard makeStatus == errAuthorizationSuccess else {
            throw ServiceError.invalidConfiguration("The administration proof could not be created.")
        }
        return Data(bytes: &externalForm, count: MemoryLayout<AuthorizationExternalForm>.size)
    }

    private func mapServiceError(_ error: Error, action: String) -> String {
        if let recipePackError = error as? RecipePackError {
            return recipePackError.description
        }
        if let serviceError = error as? ServiceError {
            switch serviceError {
            case .managementAuthorizationRequired:
                hasManagementOwner = false
                return "Management-owner authorization is required before you can \(action). Open Security and claim the management owner with administrator approval."
            case .managementOwnerMismatch:
                hasManagementOwner = false
                return "The current local user is not the approved management owner. Claim ownership as the approved user first."
            case .catalogCorrupt(let message):
                return "The catalog database is invalid: \(message)"
            case .busy(let retryAfterMilliseconds):
                return "PXE Studio is busy. Retry in \(max(retryAfterMilliseconds, 1)) ms."
            default:
                return serviceError.localizedDescription
            }
        }

        let localized = error.localizedDescription
        if localized.localizedCaseInsensitiveContains("management owner") {
            hasManagementOwner = false
            return "Management ownership must be established before \(action). Open Security settings to claim the management owner."
        }
        if localized.localizedCaseInsensitiveContains("administrat") {
            hasManagementOwner = false
            return "Administrator authorization is required for \(action)."
        }
        return localized
    }

    func setProfileEnabled(_ id: UUID, enabled: Bool) {
        guard canEditProfiles, !isPerformingCommand,
              snapshot.profiles.contains(where: { $0.id == id }) else { return }
        isPerformingCommand = true
        lastCommandLabel = enabled ? "Enabling boot profile…" : "Disabling boot profile…"
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                snapshot = try await service.setProfileEnabled(id, enabled: enabled)
            } catch {
                presentedError = mapServiceError(error, action: "update the boot profile")
            }
        }
    }

    func makeDefaultProfile(_ id: UUID) {
        guard canEditProfiles, !isPerformingCommand,
              snapshot.profiles.contains(where: { $0.id == id }) else { return }
        isPerformingCommand = true
        lastCommandLabel = "Updating the default boot profile…"
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                snapshot = try await service.makeDefaultProfile(id)
            } catch {
                presentedError = mapServiceError(error, action: "set the default boot profile")
            }
        }
    }

    func saveProfile(_ profile: PXECore.BootProfile) {
        guard canEditProfiles, !isPerformingCommand else { return }
        isPerformingCommand = true
        lastCommandLabel = "Saving boot profile…"
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                snapshot = try await service.upsertProfile(profile)
                selectedProfileID = profile.id
            } catch {
                presentedError = mapServiceError(error, action: "save the boot profile")
            }
        }
    }

    func deleteProfile(_ profile: StudioBootProfile) {
        guard canEditProfiles, !isPerformingCommand else { return }
        isPerformingCommand = true
        lastCommandLabel = "Deleting boot profile…"
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                snapshot = try await service.removeProfile(
                    id: profile.id,
                    expectedRevision: profile.revision
                )
                selectedProfileID = snapshot.profiles.first?.id
            } catch {
                presentedError = mapServiceError(error, action: "delete the boot profile")
            }
        }
    }

    func moveProfile(_ id: UUID, direction: Int) {
        guard canReorderProfiles, !isPerformingCommand else { return }
        guard let source = snapshot.profiles.firstIndex(where: { $0.id == id }) else { return }
        let destination = source + direction
        guard snapshot.profiles.indices.contains(destination) else { return }
        var ordered = snapshot.profiles
        ordered.swapAt(source, destination)
        commitProfileOrder(ordered)
    }

    func moveProfiles(fromOffsets offsets: IndexSet, toOffset destination: Int) {
        guard canReorderProfiles, !isPerformingCommand, !offsets.isEmpty else { return }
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
        isPerformingCommand = true
        lastCommandLabel = "Reordering boot profiles…"
        Task {
            defer {
                isPerformingCommand = false
                lastCommandLabel = nil
            }
            do {
                snapshot = try await service.reorderProfiles(order)
            } catch {
                presentedError = mapServiceError(error, action: "reorder boot profiles")
            }
        }
    }

    func refreshHelperStatus() {
        helperStatus = helperRegistration.status
        let detail: String
        let status: StudioDiagnosticStatus
        switch helperStatus {
        case .enabled:
            detail = "The signed privileged helper is enabled and ready for an authenticated XPC connection."
            status = .passed
        case .requiresApproval:
            detail = "macOS requires approval in Login Items before the helper can run."
            status = .warning
        case .notRegistered:
            detail = "The helper is bundled but has not been registered."
            status = .warning
        case .notFound:
            detail = "Helper metadata is unavailable. PXE services cannot start until the signed helper is present."
            status = .warning
        }

        if let index = snapshot.diagnostics.firstIndex(where: { Self.isHelperDiagnostic($0.id, $0.title) }) {
            snapshot.diagnostics[index].detail = detail
            snapshot.diagnostics[index].status = status
        } else {
            snapshot.diagnostics.append(
                StudioDiagnosticCheck(
                    id: Self.helperDiagnosticID,
                    title: "Privileged helper",
                    detail: detail,
                    remediation: helperStatus == .requiresApproval ? "Approve PXE Studio in System Settings → General → Login Items." : nil,
                    symbol: "lock.shield",
                    status: status
                )
            )
        }
        if helperStatus != .enabled, snapshot.connectionState != .unavailable {
            snapshot.markConnectionUnavailable(at: Date(), reason: "The privileged helper is not connected.")
        }
    }

    func reconcileServiceState() {
        guard usesPrivilegedService,
              helperStatus == .enabled,
              !isReconcilingSnapshot else { return }
        isReconcilingSnapshot = true
        Task {
            defer { isReconcilingSnapshot = false }
            do {
                let refreshed = try await service.refreshSnapshot()
                if refreshed.phase == .online {
                    if refreshed.selectedInterface != "—" { interfaceName = refreshed.selectedInterface }
                    if refreshed.serverAddress != "Not configured" { serverAddress = refreshed.serverAddress }
                }
                snapshot = refreshed
                heartbeatFailureCount = 0
            } catch {
                // Registration can be enabled while launchd is still activating the
                // helper. Preserve the last observation as stale rather than
                // reporting cached services as healthy.
                if snapshot.connectionState == .available {
                    snapshot.markConnectionStale(at: Date())
                }
            }
        }
    }

    func refreshNetworkInterfaces() {
        let interfaces = StudioNetworkInterfaceDiscovery.activeWiredInterfaces()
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
        do {
            try helperRegistration.register()
            refreshHelperStatus()
            if helperStatus == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        } catch {
            refreshHelperStatus()
            presentedError = error.localizedDescription
        }
    }

    func openHelperApprovalSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    func unregisterHelper() {
        guard canUnregisterHelper else {
            presentedError = "Confirm the helper reports Offline and wait for all active work to finish before removing it."
            return
        }
        Task {
            do {
                let authoritative = try await service.refreshSnapshot()
                snapshot = authoritative
                guard authoritative.phase == .offline,
                      authoritative.authoritativeActiveWorkCount == 0 else {
                    presentedError = "The privileged helper still owns active PXE services or work. Stop them before removing it."
                    return
                }
                try await helperRegistration.unregister()
                refreshHelperStatus()
            } catch {
                presentedError = error.localizedDescription
            }
        }
    }

    func startHeartbeatLoop() {
        guard heartbeatTask == nil else { return }
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, let self else { return }
                if self.isOnline || (self.snapshot.phase == .degraded && self.heartbeatFailureCount > 0) {
                    let interfaces = StudioNetworkInterfaceDiscovery.activeWiredInterfaces()
                    self.availableInterfaces = interfaces
                    if self.isOnline {
                        guard let selected = interfaces.first(where: { $0.name == self.interfaceName }),
                              selected.address == self.serverAddress else {
                            do {
                                self.snapshot = try await self.service.stop()
                                self.presentedError = "The selected Ethernet link or IPv4 address changed. PXE services were stopped so they cannot advertise a stale boot server address."
                            } catch {
                                self.snapshot.phase = .degraded
                                self.presentedError = "The Ethernet link or IPv4 address changed, but the helper did not confirm shutdown: \(error.localizedDescription). Its lease is no longer being renewed and it must fail closed within 30 seconds."
                            }
                            continue
                        }
                    }
                    do {
                        self.snapshot = try await self.service.heartbeat()
                        self.heartbeatFailureCount = 0
                    } catch {
                        self.heartbeatFailureCount += 1
                        if let latest = try? await self.service.refreshSnapshot(), latest.phase == .offline {
                            self.snapshot = latest
                            self.heartbeatFailureCount = 0
                        } else {
                            if self.heartbeatFailureCount >= 3 {
                                self.snapshot.markConnectionUnavailable(
                                    at: Date(),
                                    reason: "The privileged helper could not be reached after three consecutive observations."
                                )
                            } else {
                                self.snapshot.markConnectionStale(at: Date())
                            }
                            if self.heartbeatFailureCount == 1 {
                                self.presentedError = "The helper heartbeat was interrupted. PXE Studio is reconnecting; the daemon will stop listeners automatically if its 30-second lease cannot be renewed."
                            }
                        }
                    }
                }
            }
        }
    }

    func prepareForApplicationTermination() {
        heartbeatTask?.cancel()
        heartbeatTask = nil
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
        diagnosticsConfigurationFingerprint = nil
        snapshot.diagnostics.removeAll {
            !Self.isHelperDiagnostic($0.id, $0.title)
        }
    }

    private static func isHelperDiagnostic(_ id: String, _ title: String) -> Bool {
        normalizedDiagnosticID(id) == helperDiagnosticID
            || title.localizedCaseInsensitiveContains("privileged helper")
    }

    private static func normalizedDiagnosticID(_ id: String) -> String {
        guard id.hasPrefix(fullPreflightDiagnosticPrefix) else { return id }
        return String(id.dropFirst(fullPreflightDiagnosticPrefix.count))
    }

    @discardableResult
    func stopForApplicationTermination() async -> Bool {
        if snapshot.phase != .offline {
            do {
                snapshot = try await service.stop()
            } catch {
                snapshot.phase = .degraded
                presentedError = "PXE Studio could not confirm that its privileged services stopped: \(error.localizedDescription). Keep the app open and retry; the service lease will otherwise fail closed."
                return false
            }
        }
        heartbeatTask?.cancel()
        heartbeatTask = nil
        service.prepareForApplicationTermination()
        snapshot.phase = .offline
        return true
    }
}

@MainActor
final class StudioAppDelegate: NSObject, NSApplicationDelegate {
    weak var model: StudioAppModel?
    private var terminationInProgress = false

    func applicationDidBecomeActive(_ notification: Notification) {
        model?.refreshHelperStatus()
        model?.refreshNetworkInterfaces()
        model?.reconcileServiceState()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let model else { return .terminateNow }
        if terminationInProgress { return .terminateLater }

        if model.isImporting {
            let alert = NSAlert()
            alert.messageText = "ISO import is still running"
            alert.informativeText = "Wait for the managed copy and validation to finish before quitting PXE Studio."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Keep PXE Studio Open")
            alert.runModal()
            return .terminateCancel
        }

        if model.snapshot.phase != .offline {
            let alert = NSAlert()
            alert.messageText = model.activeWorkMayExist ? "Stop active or unobserved PXE work and quit?" : "Stop the PXE server and quit?"
            alert.informativeText = model.activeWorkMayExist
                ? "Quitting will interrupt active client sessions, stop network services, and close temporary shares."
                : "A client may still be booting when transfer telemetry is unavailable. Quitting stops network services and closes temporary shares."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Stop & Quit")
            alert.addButton(withTitle: "Cancel")
            if alert.runModal() != .alertFirstButtonReturn {
                return .terminateCancel
            }
        }

        guard model.snapshot.phase != .offline else {
            model.prepareForApplicationTermination()
            return .terminateNow
        }

        terminationInProgress = true
        Task { @MainActor in
            let stoppedCleanly = await model.stopForApplicationTermination()
            terminationInProgress = false
            sender.reply(toApplicationShouldTerminate: stoppedCleanly)
        }
        return .terminateLater
    }
}
