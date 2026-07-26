import Foundation
import PXECore
import PXEServiceKit

@MainActor
protocol StudioServiceFacade: AnyObject {
    var modeDescription: String { get }
    var initialSnapshot: StudioSnapshot { get }
    var requiresEnabledHelper: Bool { get }
    var supportsProfileEditing: Bool { get }
    var isLocalPreview: Bool { get }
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
    func runDiagnostics(configuration: StudioServerConfiguration) async throws -> StudioSnapshot
    func heartbeat() async throws -> StudioSnapshot
    func prepareForApplicationTermination()
}

enum StudioServiceError: LocalizedError {
    case invalidImage
    case helperUnavailable

    var errorDescription: String? {
        switch self {
        case .invalidImage: "The selected file is not a readable ISO image."
        case .helperUnavailable: "PXE Studio could not reach its privileged helper."
        }
    }
}

/// A safe local adapter used while no authenticated XPC endpoint is available.
/// It never binds a port or changes the host network. Replace this facade with
/// the PXEServiceKit XPC client at composition time once the helper is approved.
@MainActor
final class LocalStudioService: StudioServiceFacade {
    private var snapshot: StudioSnapshot
    private var librarySources: [StudioLibrarySource] = []
    private var discoveredLibraryImages: [StudioDiscoveredLibraryImage] = []

    let modeDescription = "Local preview · no network changes"
    var initialSnapshot: StudioSnapshot { snapshot }
    let requiresEnabledHelper = false
    let supportsProfileEditing = true
    let isLocalPreview = true

    init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        snapshot = StudioSnapshot.visualFixture(named: environment["PXE_STUDIO_FIXTURE_STATE"])
    }

    func start(configuration: StudioServerConfiguration) async throws -> StudioSnapshot {
        snapshot.phase = .starting
        try await Task.sleep(for: .milliseconds(650))
        snapshot.phase = .online
        snapshot.selectedInterface = configuration.interfaceName
        snapshot.serverAddress = configuration.address
        snapshot.services = snapshot.services.map { state in
            StudioServiceState(
                kind: state.kind,
                isHealthy: state.kind != .smb,
                detail: state.kind == .smb ? "Ready on demand" : "Listening · \(state.kind.endpoint(httpPort: configuration.httpPort))"
            )
        }
        snapshot.sessions = StudioSnapshot.demo.sessions.map { session in
            var active = session
            if active.deviceName.contains("ASUS") {
                active.stage = .transferring
                active.progress = 0.68
                active.bytesPerSecond = 87_400_000
            } else {
                active.stage = .menu
                active.progress = 0.12
                active.bytesPerSecond = 2_600_000
            }
            active.lastSeen = .now
            return active
        }
        let now = Date()
        snapshot.throughput = (0..<30).map { index in
            let wave = sin(Double(index) * 0.48) * 13
            let lift = index > 16 ? 31.0 : 12.0
            return StudioThroughputPoint(
                date: now.addingTimeInterval(Double(index - 29) * 6),
                megabytesPerSecond: max(0, lift + wave + Double(index % 4) * 3.6)
            )
        }
        snapshot.activity.insert(
            StudioActivityEvent(id: UUID(), date: .now, level: .success, title: "PXE services started", detail: "Proxy mode is advertising on \(configuration.interfaceName).", symbol: "power.circle.fill"),
            at: 0
        )
        snapshot.revision += 1
        return snapshot
    }

    func stop() async throws -> StudioSnapshot {
        snapshot.phase = .stopping
        try await Task.sleep(for: .milliseconds(450))
        stopImmediately()
        snapshot.activity.insert(
            StudioActivityEvent(id: UUID(), date: .now, level: .info, title: "PXE services stopped", detail: "Listeners and temporary shares were closed.", symbol: "stop.circle.fill"),
            at: 0
        )
        snapshot.revision += 1
        return snapshot
    }

    func refreshSnapshot() async throws -> StudioSnapshot { snapshot }

    func importImage(from url: URL) async throws -> StudioSnapshot {
        guard url.pathExtension.lowercased() == "iso" else {
            throw StudioServiceError.invalidImage
        }

        let pendingID = UUID()
        snapshot.images.insert(
            StudioBootImage(
                id: pendingID,
                name: url.deletingPathExtension().lastPathComponent,
                release: "Detecting…",
                family: .custom,
                architecture: "Detecting",
                sizeBytes: 0,
                readiness: .importing,
                secureBoot: false,
                checksum: "Calculating…",
                importedAt: .now,
                note: "Inspecting the image and matching a boot recipe."
            ),
            at: 0
        )

        try await Task.sleep(for: .milliseconds(900))
        if let index = snapshot.images.firstIndex(where: { $0.id == pendingID }) {
            let lower = url.lastPathComponent.lowercased()
            let family: StudioImageFamily
            if lower.contains("ubuntu") { family = .ubuntu }
            else if lower.contains("debian") { family = .debian }
            else if lower.contains("fedora") { family = .fedora }
            else if lower.contains("arch") { family = .arch }
            else if lower.contains("win") { family = .windows }
            else { family = .custom }

            snapshot.images[index].family = family
            snapshot.images[index].release = family == .custom ? "Unknown release" : "Detected recipe"
            snapshot.images[index].architecture = "x86-64"
            snapshot.images[index].sizeBytes = 2_800_000_000
            snapshot.images[index].readiness = family == .custom ? .unsupported : .ready
            snapshot.images[index].secureBoot = family != .custom
            snapshot.images[index].checksum = "b81e…\(String(pendingID.uuidString.prefix(4)).lowercased())"
            snapshot.images[index].note = family == .custom ? "No bundled recipe matches this image." : nil
        }
        snapshot.libraryBytes = snapshot.images.reduce(0) { $0 + $1.sizeBytes }
        snapshot.activity.insert(
            StudioActivityEvent(id: UUID(), date: .now, level: .success, title: "Import complete", detail: url.lastPathComponent, symbol: "square.and.arrow.down.fill"),
            at: 0
        )
        snapshot.revision += 1
        return snapshot
    }

    func removeImage(id: UUID) async throws -> StudioSnapshot {
        try await Task.sleep(for: .milliseconds(250))
        snapshot.images.removeAll { $0.id == id }
        snapshot.libraryBytes = snapshot.images.reduce(0) { $0 + $1.sizeBytes }
        snapshot.revision += 1
        return snapshot
    }

    func claimManagementOwner(proof: Data) async throws {}

    func listLibrarySources() async throws -> StudioLibrarySourceListing {
        return StudioLibrarySourceListing(sources: librarySources, discoveredImages: discoveredLibraryImages)
    }

    func preflightImageRemoval(imageID: UUID) async throws -> StudioImageRemovalPreflight {
        let exists = snapshot.images.contains { $0.id == imageID }
        let resolved: [StudioResolvedImageRemovalTarget] = exists
            ? [
                .init(core: PXECore.ResolvedImageRemovalTarget(target: .catalogRecord, ownership: .metadata, exists: true)),
                .init(core: PXECore.ResolvedImageRemovalTarget(target: .managedISOCopy, ownership: .pxeStudioManaged, exists: true)),
                .init(core: PXECore.ResolvedImageRemovalTarget(target: .extractedAssets, ownership: .pxeStudioManaged, exists: true))
            ]
            : []
        var blockers = exists ? [] : ["The managed image no longer exists."]
        if exists &&
            ProcessInfo.processInfo.environment["PXE_STUDIO_FIXTURE_REMOVAL"] == "blocked" {
            blockers.append("Removal is blocked in this Local Preview fixture.")
        }
        let confirmationToken = blockers.isEmpty ? UUID() : nil
        return StudioImageRemovalPreflight(
            imageID: imageID,
            catalogRevision: UInt64(snapshot.revision),
            resolvedTargets: resolved,
            blockers: blockers,
            confirmationToken: confirmationToken,
            expiresAt: blockers.isEmpty ? Date().addingTimeInterval(60) : nil
        )
    }

    func executeImageRemoval(_ preflight: StudioImageRemovalPreflight) async throws -> StudioSnapshot {
        guard preflight.canExecute else {
            throw StudioServiceError.invalidImage
        }
        snapshot.images.removeAll { $0.id == preflight.imageID }
        snapshot.libraryBytes = snapshot.images.reduce(0) { $0 + $1.sizeBytes }
        snapshot.revision += 1
        return snapshot
    }

    func upsertLibrarySource(_ source: StudioLibrarySource) async throws -> StudioLibrarySourceListing {
        if let index = librarySources.firstIndex(where: { $0.id == source.id }) {
            librarySources[index] = source
        } else {
            librarySources.append(source)
        }
        return StudioLibrarySourceListing(sources: librarySources, discoveredImages: discoveredLibraryImages)
    }

    func removeLibrarySource(_ sourceID: UUID) async throws -> StudioLibrarySourceListing {
        librarySources.removeAll { $0.id == sourceID }
        discoveredLibraryImages.removeAll { $0.sourceID == sourceID }
        return StudioLibrarySourceListing(sources: librarySources, discoveredImages: discoveredLibraryImages)
    }

    func commitLibrarySourceScan(_ result: PXECore.LibrarySourceScanResult) async throws -> StudioLibrarySourceListing {
        discoveredLibraryImages.removeAll { $0.sourceID == result.sourceID }
        if result.outcome == .completed {
            let sourceName = librarySources.first { $0.id == result.sourceID }?.name ?? "Unknown source"
            discoveredLibraryImages.append(contentsOf: result.images.map { StudioDiscoveredLibraryImage(core: $0, sourceName: sourceName) })
        }
        if let index = librarySources.firstIndex(where: { $0.id == result.sourceID }) {
            librarySources[index].availability = StudioLibrarySourceAvailability(core: result.availability)
            librarySources[index].errorCode = result.errorCode
            librarySources[index].errorMessage = result.errorMessage
            librarySources[index].bookmarkIsStale = result.bookmarkWasStale
            librarySources[index].lastScanAttemptedAt = result.completedAt
            if result.outcome == .completed { librarySources[index].lastScanSucceededAt = result.completedAt }
        }
        return StudioLibrarySourceListing(sources: librarySources, discoveredImages: discoveredLibraryImages)
    }

    func runDiagnostics(configuration: StudioServerConfiguration) async throws -> StudioSnapshot {
        snapshot.diagnostics = snapshot.diagnostics.map { check in
            var running = check
            running.status = .running
            return running
        }
        try await Task.sleep(for: .milliseconds(800))
        snapshot.diagnostics = snapshot.diagnostics.map { check in
            var result = check
            result.status = check.title == "Privileged helper" ? .warning : .passed
            return result
        }
        snapshot.activity.insert(
            StudioActivityEvent(id: UUID(), date: .now, level: .info, title: "Diagnostics completed", detail: "3 checks passed · 1 item needs review", symbol: "stethoscope"),
            at: 0
        )
        snapshot.revision += 1
        return snapshot
    }

    func heartbeat() async throws -> StudioSnapshot {
        guard snapshot.phase == .online else { return snapshot }
        snapshot.sessions = snapshot.sessions.map { session in
            var updated = session
            updated.lastSeen = .now
            return updated
        }
        return snapshot
    }

    func prepareForApplicationTermination() {
        stopImmediately()
    }

    private func stopImmediately() {
        snapshot.phase = .offline
        snapshot.services = StudioServiceKind.allCases.map {
            StudioServiceState(kind: $0, isHealthy: false, detail: "Stopped")
        }
        snapshot.sessions = snapshot.sessions.map { session in
            var ended = session
            ended.stage = .complete
            ended.progress = 1
            ended.bytesPerSecond = 0
            return ended
        }
        snapshot.throughput = snapshot.throughput.map {
            StudioThroughputPoint(date: $0.date, megabytesPerSecond: 0)
        }
    }
}

@MainActor
enum StudioServiceEnvironment {
    static func makeDefault() -> any StudioServiceFacade {
        let environment = ProcessInfo.processInfo.environment
#if DEBUG
        if environment["PXE_STUDIO_DEMO_MODE"] == "1" {
            return LocalStudioService()
        }
        if environment["PXE_STUDIO_SERVICE_MODE"] != "production" {
            return LocalStudioService()
        }
#endif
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
    let supportsProfileEditing = false
    let isLocalPreview = false

    func start(configuration: StudioServerConfiguration) async throws -> StudioSnapshot {
        try await connect()
        let response = try await client.send(kind: .start, payload: configuration)
        snapshot = try decodeSnapshot(response)
        return snapshot
    }

    func stop() async throws -> StudioSnapshot {
        try await connect()
        let payload = ProductionStopPayload(reason: "applicationQuit", gracePeriod: 10)
        let response = try await client.send(kind: .stop, payload: payload)
        snapshot = try decodeSnapshot(response)
        return snapshot
    }

    func refreshSnapshot() async throws -> StudioSnapshot {
        try await connect()
        let response = try await client.send(kind: .snapshot, payload: ProductionEmptyPayload())
        snapshot = try decodeSnapshot(response)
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
        snapshot = try decodeSnapshot(response)
        return snapshot
    }

    func removeImage(id: UUID) async throws -> StudioSnapshot {
        try await connect()
        let preflight = try await preflightImageRemoval(imageID: id)
        return try await executeImageRemoval(preflight)
    }

    func claimManagementOwner(proof: Data) async throws {
        try await connect()
        let payload = PXECore.ManagementOwnerClaim(authorizationExternalForm: proof)
        _ = try await client.send(kind: .claimManagementOwner, payload: payload)
    }

    func listLibrarySources() async throws -> StudioLibrarySourceListing {
        try await connect()
        let response = try await client.send(
            kind: .listLibrarySources,
            payload: PXECore.LibrarySourceListingRequest()
        )
        let backend = try JSONDecoder().decode(PXECore.LibrarySourceListing.self, from: response.payload)
        return adapt(backend)
    }

    func preflightImageRemoval(imageID: UUID) async throws -> StudioImageRemovalPreflight {
        try await connect()
        let request = PXECore.ImageRemovalPreflightRequest(
            imageID: imageID,
            targets: [.catalogRecord, .managedISOCopy, .extractedAssets]
        )
        let response = try await client.send(kind: .preflightImageRemoval, payload: request)
        let preflight = try JSONDecoder().decode(PXECore.ImageRemovalPreflight.self, from: response.payload)
        return StudioImageRemovalPreflight(core: preflight)
    }

    func executeImageRemoval(_ preflight: StudioImageRemovalPreflight) async throws -> StudioSnapshot {
        try await connect()
        let response = try await client.send(kind: .removeImage, payload: preflight.asCore())
        snapshot = try decodeSnapshot(response)
        return snapshot
    }

    func upsertLibrarySource(_ source: StudioLibrarySource) async throws -> StudioLibrarySourceListing {
        try await connect()
        let response = try await client.send(kind: .upsertLibrarySource, payload: PXECore.LibrarySourceUpsertRequest(source: source.asCore()))
        let backend = try JSONDecoder().decode(PXECore.LibrarySourceListing.self, from: response.payload)
        return adapt(backend)
    }

    func removeLibrarySource(_ sourceID: UUID) async throws -> StudioLibrarySourceListing {
        try await connect()
        let response = try await client.send(
            kind: .removeLibrarySource,
            payload: PXECore.LibrarySourceRemovalRequest(sourceID: sourceID)
        )
        let backend = try JSONDecoder().decode(PXECore.LibrarySourceListing.self, from: response.payload)
        return adapt(backend)
    }

    func commitLibrarySourceScan(_ result: PXECore.LibrarySourceScanResult) async throws -> StudioLibrarySourceListing {
        try await connect()
        let response = try await client.send(
            kind: .commitLibrarySourceScan,
            payload: PXECore.LibrarySourceScanCommitRequest(result: result)
        )
        let backend = try JSONDecoder().decode(PXECore.LibrarySourceListing.self, from: response.payload)
        return adapt(backend)
    }

    func runDiagnostics(configuration: StudioServerConfiguration) async throws -> StudioSnapshot {
        try await connect()
        let response = try await client.send(
            kind: .diagnostics,
            payload: DaemonDiagnosticPayload(
                selectedInterface: configuration.interfaceName,
                address: configuration.address,
                httpPort: configuration.httpPort
            )
        )
        snapshot = try decodeSnapshot(response)
        return snapshot
    }

    func heartbeat() async throws -> StudioSnapshot {
        try await connect()
        do {
            let response = try await client.send(
                kind: .heartbeat,
                payload: ProcessInfo.processInfo.processIdentifier
            )
            snapshot = try decodeSnapshot(response)
            return snapshot
        } catch {
            resetConnection()
            try await connect()
            let response = try await client.send(
                kind: .heartbeat,
                payload: ProcessInfo.processInfo.processIdentifier
            )
            snapshot = try decodeSnapshot(response)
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

    private func decodeSnapshot(_ response: DaemonXPCResponse) throws -> StudioSnapshot {
        guard !response.payload.isEmpty else {
            throw StudioServiceError.helperUnavailable
        }
        let backend = try JSONDecoder().decode(PXECore.ServiceSnapshot.self, from: response.payload)
        return adapt(backend)
    }

    private func adapt(_ backend: PXECore.ServiceSnapshot) -> StudioSnapshot {
        let images = backend.images.map(adaptImage)
        let imageNames = Dictionary(uniqueKeysWithValues: images.map { ($0.id, $0.name) })
        let sessions = backend.sessions.map { adaptSession($0, imageNames: imageNames) }
        let isRunning = backend.state == .running
        let configuredHTTPPort = backend.configuration?.httpPort ?? 8080
        let now = Date()
        var throughput = snapshot.throughput.suffix(29).map { $0 }
        throughput.append(
            StudioThroughputPoint(
                date: now,
                megabytesPerSecond: Double(backend.throughput.bytesPerSecond) / 1_000_000
            )
        )

        return StudioSnapshot(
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
                StudioServiceState(
                    kind: kind,
                    isHealthy: isRunning && kind != .smb,
                    detail: isRunning ? (kind == .smb ? "Ready on demand" : "Listening · \(kind.endpoint(httpPort: configuredHTTPPort))") : "Stopped"
                )
            },
            throughput: throughput,
            activity: snapshot.activity,
            diagnostics: adaptDiagnostics(backend.diagnostics),
            authoritativeActiveWorkCount: backend.activeTransferCount,
            libraryBytes: images.reduce(0) { $0 + $1.sizeBytes },
            revision: Int(clamping: backend.revision)
        )
    }

    private func adaptImage(_ image: PXECore.BootImage) -> StudioBootImage {
        StudioBootImage(
            id: image.id,
            name: image.displayName,
            release: image.operatingSystem.release ?? "Unknown release",
            family: adaptFamily(image.operatingSystem.family),
            architecture: image.operatingSystem.architecture.rawValue.replacingOccurrences(of: "_", with: "-"),
            sizeBytes: image.byteCount,
            readiness: adaptReadiness(image.status),
            secureBoot: image.secureBootPolicy != .unsupported,
            firmwareModes: image.supportedFirmware.map { mode in
                switch mode {
                case .legacyBIOS: "BIOS"
                case .uefiX64: "UEFI"
                }
            } + (image.secureBootPolicy == .supported || image.secureBootPolicy == .required ? ["Secure Boot"] : []),
            checksum: image.sha256,
            importedAt: image.importedAt,
            note: image.statusMessage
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
            bytesPerSecond: 0,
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
                return [StudioDiagnosticCheck(
                    id: "report-\(report.kind.rawValue)",
                    title: report.kind.rawValue,
                    detail: report.summary,
                    remediation: nil,
                    symbol: "stethoscope",
                    status: adaptDiagnosticStatus(report.status)
                )]
            }
            return report.findings.map { finding in
                StudioDiagnosticCheck(
                    id: "\(report.kind.rawValue)-\(finding.id)",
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

private struct ProductionStopPayload: Codable, Sendable {
    let reason: String
    let gracePeriod: TimeInterval
}

private struct ProductionEmptyPayload: Codable, Sendable {}
