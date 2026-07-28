import Foundation
import PXECore

public struct BackendCapabilities: Codable, Sendable, Equatable {
    public static let protocolVersion = 2
    public var negotiatedVersion: Int
    public var supportsProxyDHCP: Bool
    public var supportsWindowsSMB: Bool
    public var supportsRangeRequests: Bool

    public init(negotiatedVersion: Int) {
        self.negotiatedVersion = negotiatedVersion
        self.supportsProxyDHCP = true
        // The share primitive exists, but the end-to-end WinPE/session pipeline is
        // deliberately gated until physical Windows 10/11 acceptance passes.
        self.supportsWindowsSMB = false
        self.supportsRangeRequests = true
    }
}

/// In-process control surface intended to be wrapped by the signed XPC transport in the app bundle.
public actor ServiceControlFacade {
    private let coordinator: PXEServiceCoordinator
    private let library: ManagedLibrary
    private let diagnostics: DiagnosticEngine

    public init(coordinator: PXEServiceCoordinator, library: ManagedLibrary, diagnostics: DiagnosticEngine) {
        self.coordinator = coordinator
        self.library = library
        self.diagnostics = diagnostics
    }

    public func negotiateVersion(clientVersion: Int) throws -> BackendCapabilities {
        guard clientVersion >= BackendCapabilities.protocolVersion else {
            throw ServiceError.invalidConfiguration("Service protocol v2 is required.")
        }
        return BackendCapabilities(negotiatedVersion: BackendCapabilities.protocolVersion)
    }

    public func getSnapshot() async throws -> (service: BackendServiceSnapshot, catalog: ImageCatalog) {
        let snap = try await library.catalogSnapshot()
        return (await coordinator.snapshot(), snap.legacyCatalog())
    }

    public func startServer(configuration: BackendStartConfiguration) async throws -> ServiceLease {
        try await coordinator.start(configuration)
    }

    public func heartbeat(leaseID: UUID, ownerPID: Int32) async throws -> ServiceLease {
        try await coordinator.heartbeat(leaseID: leaseID, ownerPID: ownerPID)
    }

    public func stopServer(leaseID: UUID) async throws {
        try await coordinator.stop(leaseID: leaseID)
    }

    public func importImage(
        from sourceURL: URL,
        options: ImportOptions = ImportOptions(),
        progress: ManagedLibrary.ProgressHandler? = nil
    ) async throws -> ManagedBootImage {
        let canonical = try await library.importISO(from: sourceURL, options: options, progress: progress)
        let snap = ManagedLibrary.CatalogSnapshot(images: [canonical])
        return snap.legacyCatalog().images.first!
    }

    public func removeImage(id: UUID) async throws -> Bool {
        try await library.removeImage(id: id)
    }

    public func runDiagnostics(_ configuration: DiagnosticConfiguration) async -> [BackendDiagnostic] {
        await diagnostics.run(configuration)
    }
}
