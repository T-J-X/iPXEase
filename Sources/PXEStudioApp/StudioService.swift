import Foundation
import PXECore
import PXEServiceKit

@MainActor
protocol StudioServiceFacade: AnyObject {
    var modeDescription: String { get }
    var initialSnapshot: StudioSnapshot { get }
    var requiresEnabledHelper: Bool { get }
    var supportsProfileEditing: Bool { get }
    func start(configuration: StudioServerConfiguration) async throws -> StudioSnapshot
    func stop() async throws -> StudioSnapshot
    func refreshSnapshot() async throws -> StudioSnapshot
    func importImage(from url: URL) async throws -> StudioSnapshot
    func removeImage(id: UUID) async throws -> StudioSnapshot
    func claimManagementOwner(proof: Data) async throws
    func listLibrarySources() async throws -> StudioLibrarySourceListing
    func preflightImageRemoval(imageID: UUID) async throws -> StudioImageRemovalPreflight
    func executeImageRemoval(_ preflight: StudioImageRemovalPreflight) async throws -> StudioSnapshot
    func upsertLibrarySource(_ source: StudioLibrarySource) async throws -> StudioLibrarySourceListing
    func removeLibrarySource(_ sourceID: UUID) async throws -> StudioLibrarySourceListing
    func commitLibrarySourceScan(_ result: PXECore.LibrarySourceScanResult) async throws -> StudioLibrarySourceListing
    func setProfileEnabled(_ id: UUID, enabled: Bool) async throws -> StudioSnapshot
    func makeDefaultProfile(_ id: UUID) async throws -> StudioSnapshot
    func runDiagnostics(configuration: StudioServerConfiguration) async throws -> StudioSnapshot
    func heartbeat() async throws -> StudioSnapshot
    func prepareForApplicationTermination()
}

enum StudioServiceError: LocalizedError {
    case invalidImage
    case helperUnavailable
    case profileUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidImage: "The selected file is not a readable ISO image."
        case .helperUnavailable: "PXE Studio could not reach its privileged helper."
        case .profileUnavailable: "The selected boot profile no longer exists."
        }
    }
}

@MainActor
enum StudioServiceEnvironment {
    static func makeDefault(environment _: [String: String] = ProcessInfo.processInfo.environment) -> any StudioServiceFacade {
        return ProductionStudioService()
    }
}

/// Production composition root for the signed launch daemon. Constructing this
/// adapter only creates inert registration/connection objects; it never installs
/// the helper or starts a listener. Privileged work begins only after an explicit
/// user action and an enabled SMAppService registration.
@MainActor
final class ProductionStudioService: StudioServiceFacade {
    private let registration = HelperServiceRegistration()
    private var client = ServiceXPCClient()
    private var isConnected = false
    private var snapshot = StudioSnapshot.empty
    private var imageRemovalCommandIDs: [UUID: UUID] = [:]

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
    let supportsProfileEditing = true

    func start(configuration: StudioServerConfiguration) async throws -> StudioSnapshot {
        try await connect()
        let response = try await client.send(payload: .start(DaemonStartPayload(
            interfaceName: configuration.interfaceName,
            address: configuration.address,
            httpPort: configuration.httpPort,
            proxyModeOnly: configuration.proxyModeOnly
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

    func refreshSnapshot() async throws -> StudioSnapshot {
        try await connect()
        let response = try await client.send(payload: .snapshot(PXECore.SnapshotRequest()))
        snapshot = try await decodeSnapshot(response)
        return snapshot
    }

    func importImage(from url: URL) async throws -> StudioSnapshot {
        guard url.pathExtension.lowercased() == "iso" else {
            throw StudioServiceError.invalidImage
        }
        try await connect()

        // Keep the security-scoped grant alive until the helper has consumed the
        // descriptor. The helper receives no client-controlled filesystem path.
        let didAccessSecurityScope = url.startAccessingSecurityScopedResource()
        defer {
            if didAccessSecurityScope {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: url)
        } catch {
            throw StudioServiceError.invalidImage
        }
        defer { try? handle.close() }

        let payload = DaemonImportPayload(originalFilename: url.lastPathComponent)
        let response = try await client.importImage(readOnlyFileHandle: handle, payload: payload)
        snapshot = try await decodeSnapshot(response)
        return snapshot
    }

    func removeImage(id: UUID) async throws -> StudioSnapshot {
        try await connect()
        let preflight = try await preflightImageRemoval(imageID: id)
        return try await executeImageRemoval(preflight)
    }

    func claimManagementOwner(proof: Data) async throws {
        try await connect()
        _ = try await client.send(payload: .claimManagementOwner(
            PXECore.ManagementOwnerClaim(authorizationExternalForm: proof)
        ))
    }

    func listLibrarySources() async throws -> StudioLibrarySourceListing {
        try await connect()
        let response = try await client.send(payload: .listLibrarySources(
            PXECore.LibrarySourceListingRequest()
        ))
        return adapt(try decodeLibrarySourceListing(response))
    }

    func preflightImageRemoval(imageID: UUID) async throws -> StudioImageRemovalPreflight {
        try await connect()
        let payload = PXECore.ImageRemovalPreflightRequest(
            imageID: imageID,
            targets: [.catalogRecord, .managedISOCopy, .extractedAssets]
        )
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
        guard case .imageRemoved(let typed) = try response.successPayload(for: request) else {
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
        snapshot = adapt(hydratedSnapshot)
        if response.cleanupPending {
            snapshot.activity.insert(
                StudioActivityEvent(
                    id: response.operationID,
                    date: .now,
                    level: .warning,
                    title: "Image removed; cleanup pending",
                    detail: response.auditResult.message,
                    symbol: "exclamationmark.triangle.fill"
                ),
                at: 0
            )
        }
        return snapshot
    }

    func upsertLibrarySource(_ source: StudioLibrarySource) async throws -> StudioLibrarySourceListing {
        try await connect()
        let response = try await client.send(payload: .upsertLibrarySource(
            PXECore.LibrarySourceUpsertRequest(source: source.asCore())
        ))
        return adapt(try decodeLibrarySourceListing(response))
    }

    func removeLibrarySource(_ sourceID: UUID) async throws -> StudioLibrarySourceListing {
        try await connect()
        let response = try await client.send(payload: .removeLibrarySource(
            PXECore.LibrarySourceRemovalRequest(sourceID: sourceID)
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

    func setProfileEnabled(_ id: UUID, enabled: Bool) async throws -> StudioSnapshot {
        var profile = try await catalogProfile(id: id)
        profile.isEnabled = enabled
        if !enabled { profile.isDefault = false }
        profile.updatedAt = Date()
        _ = try await mutateCatalogMetadata(.upsertProfile(profile))
        return try await refreshSnapshot()
    }

    func makeDefaultProfile(_ id: UUID) async throws -> StudioSnapshot {
        var profile = try await catalogProfile(id: id)
        profile.isEnabled = true
        profile.isDefault = true
        profile.updatedAt = Date()
        _ = try await mutateCatalogMetadata(.upsertProfile(profile))
        return try await refreshSnapshot()
    }

    private func catalogProfile(id: UUID) async throws -> PXECore.BootProfile {
        if let profile = try await catalogProfiles().first(where: { $0.id == id }) {
            return profile
        }
        throw StudioServiceError.profileUnavailable
    }

    private func catalogProfiles() async throws -> [PXECore.BootProfile] {
        try await connect()
        return try await collectCatalogProfiles { [self] request in
            let response = try await client.send(payload: .listCatalogMetadata(request))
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
        try await connect()
        do {
            let response = try await client.send(payload: .heartbeat(DaemonHeartbeatPayload(
                processIdentifier: ProcessInfo.processInfo.processIdentifier
            )))
            snapshot = try await decodeSnapshot(response)
            return snapshot
        } catch {
            resetConnection()
            try await connect()
            let response = try await client.send(payload: .heartbeat(DaemonHeartbeatPayload(
                processIdentifier: ProcessInfo.processInfo.processIdentifier
            )))
            snapshot = try await decodeSnapshot(response)
            return snapshot
        }
    }

    func prepareForApplicationTermination() {
        resetConnection()
    }

    private func connect() async throws {
        guard registration.status == .enabled else {
            throw StudioServiceError.helperUnavailable
        }
        if !isConnected {
            client.resume()
            _ = try await client.negotiateVersion()
            isConnected = true
        }
    }

    private func resetConnection() {
        client.invalidate()
        client = ServiceXPCClient()
        isConnected = false
    }

    private func sendWithReconnectRetry(_ request: DaemonXPCRequest) async throws -> DaemonXPCResponse {
        do {
            return try await client.send(request)
        } catch let error as ServiceError {
            throw error
        } catch {
            resetConnection()
            try await connect()
            return try await client.send(request)
        }
    }

    private func decodeSnapshot(_ response: DaemonXPCResponsePayload) async throws -> StudioSnapshot {
        var backend = try decodeCoreSnapshot(response)
        backend.profiles = try await catalogProfiles()
        return adapt(backend)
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

    func adapt(_ backend: PXECore.ServiceSnapshot, now: Date = Date()) -> StudioSnapshot {
        let images = backend.images.map(adaptImage)
        let imageNames = Dictionary(uniqueKeysWithValues: images.map { ($0.id, $0.name) })
        let sessions = (backend.sessions.value ?? []).map { adaptSession($0, imageNames: imageNames) }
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
        let componentByKind = Dictionary(uniqueKeysWithValues: backend.services.map { ($0.kind, $0) })

        var adapted = StudioSnapshot(
            connectionState: .available,
            phase: adaptPhase(backend.state),
            serverAddress: backend.configuration?.serverAddress.rawValue ?? snapshot.serverAddress,
            selectedInterface: backend.configuration?.interfaceName ?? snapshot.selectedInterface,
            interfaceLabel: backend.configuration?.interfaceName ?? snapshot.interfaceLabel,
            images: images,
            profiles: backend.profiles.map { profile in
                StudioBootProfile(
                    id: profile.id,
                    name: profile.name,
                    subtitle: imageNames[profile.imageID] ?? "Validated boot profile",
                    imageID: profile.imageID,
                    isEnabled: profile.isEnabled,
                    isDefault: profile.isDefault,
                    timeoutSeconds: 8,
                    firmware: profile.allowedFirmware.map(\.rawValue).joined(separator: " + ")
                )
            },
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
            activity: snapshot.activity,
            diagnostics: adaptDiagnostics(backend.diagnostics),
            authoritativeActiveWorkCount: backend.activeTransferCount.value,
            libraryBytes: images.reduce(0) { $0 + $1.sizeBytes },
            revision: Int(clamping: backend.revision),
            generatedAt: backend.updatedAt,
            staleAfter: backend.staleAfter,
            connectionChangedAt: now
        )
        if now.timeIntervalSince(backend.updatedAt) > backend.staleAfter {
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
            lastError: "The helper did not include this service in its authoritative snapshot.",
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
        let isWindows = image.operatingSystem.family == .windows
        let unqualifiedSecureBoot = image.secureBootPolicy != .unsupported
        let backendReadiness = adaptReadiness(image.status)
        let readiness: StudioImageReadiness = if backendReadiness == .ready,
                                                 isWindows || image.secureBootPolicy == .required {
            .actionRequired
        } else {
            backendReadiness
        }
        var notes = image.statusMessage.map { [$0] } ?? []
        if isWindows {
            notes.append("Windows boot remains Action Required until its release matrix and complete delivery path pass qualification.")
        }
        if unqualifiedSecureBoot {
            notes.append("Secure Boot is not qualified; any Ready state applies only to the non-Secure-Boot path.")
        }
        return StudioBootImage(
            id: image.id,
            name: image.displayName,
            release: image.operatingSystem.release ?? "Unknown release",
            family: adaptFamily(image.operatingSystem.family),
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
            checksum: image.sha256,
            importedAt: image.importedAt,
            note: notes.isEmpty ? nil : notes.joined(separator: " ")
        )
    }

    private func adaptSession(
        _ session: PXECore.ClientSession,
        imageNames: [UUID: String]
    ) -> StudioClientSession {
        StudioClientSession(
            id: session.id,
            deviceName: session.client.hostName ?? session.client.vendor ?? "PXE client",
            manufacturer: session.client.vendor ?? "Unknown vendor",
            macAddress: session.client.macAddress.rawValue,
            ipAddress: session.client.ipAddress?.rawValue ?? "Awaiting address",
            firmware: session.client.firmware?.rawValue ?? "Unknown firmware",
            architecture: session.client.architecture.rawValue,
            imageName: session.imageID.flatMap { imageNames[$0] } ?? "Boot menu",
            stage: adaptStage(session.stage),
            progress: session.stage == .completed ? 1 : 0,
            bytesPerSecond: nil,
            bytesTransferred: session.bytesTransferred,
            startedAt: session.startedAt,
            lastSeen: session.events.last?.timestamp ?? session.startedAt,
            events: session.events.sorted { $0.sequence < $1.sequence }.map {
                StudioSessionEvent(
                    id: $0.id,
                    date: $0.timestamp,
                    stage: adaptStage($0.stage),
                    message: $0.message
                )
            }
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
