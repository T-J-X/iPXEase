import Foundation

public struct BackendCapabilities: Codable, Sendable, Equatable {
    /// v22 binds the app-attributed SMB detach to the exact helper-issued
    /// server address and requires the real GUI owner process to release the
    /// temporary verification mount before credential publication.
    /// v21 added the app-attributed protected Windows SMB verification phase.
    /// v20 made the descriptor mutation/publication capability explicit:
    /// current source reconciliation and referenced preparation require a
    /// validated LibrarySourceLease. v19 remains a historical wire value in
    /// persisted envelopes, but is not accepted by the current helper.
    /// v23 adds the authenticated local Test Boot bridge and durable pre-exec gate.
    public static let protocolVersion = 23
    public static let previousProtocolVersion = 22
    public var negotiatedVersion: Int
    public var supportsProxyDHCP: Bool
    public var supportsWindowsSMB: Bool
    public var supportsRangeRequests: Bool

    public init(negotiatedVersion: Int) {
        self.negotiatedVersion = negotiatedVersion
        self.supportsProxyDHCP = true
        // Protocol v22 carries the complete protected SMB admission,
        // app-attributed verification, WinPE handoff, and revocation surface.
        // Exact images and client routes remain independently qualification-
        // gated; capability negotiation must not preserve the pre-Q2 value.
        self.supportsWindowsSMB = true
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
            throw ServiceError.invalidConfiguration(
                "Service protocol v\(BackendCapabilities.protocolVersion) is required."
            )
        }
        return BackendCapabilities(negotiatedVersion: BackendCapabilities.protocolVersion)
    }

    public func getSnapshot() async throws -> (service: BackendServiceSnapshot, catalog: ImageCatalog) {
        (await coordinator.snapshot(), try await library.catalogSnapshot())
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
        try await library.importISO(from: sourceURL, options: options, progress: progress)
    }

    public func removeImage(id: UUID) async throws -> Bool {
        try await library.removeImage(id: id)
    }

    public func runDiagnostics(_ configuration: DiagnosticConfiguration) async -> [BackendDiagnostic] {
        await diagnostics.run(configuration)
    }
}
