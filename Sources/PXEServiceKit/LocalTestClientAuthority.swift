import Foundation
import PXECore

/// Constructed only by the control plane after the existing Start/publication
/// admission has been observed. This value grants no filesystem authority.
public struct ValidatedLocalTestClientAuthority: Sendable {
    public let sessionID: UUID
    public let owner: DaemonXPCClientIdentity
    public let deploymentRun: DeploymentRunIdentity
    public let localLeaseID: UUID
    public let interfaceBinding: IPv4InterfaceBinding
    public let httpPort: Int
    public let firmware: FirmwareMode
    public let stopGeneration: UInt64
    public let maximumRuntimeSeconds: Int

    init(sessionID: UUID, owner: DaemonXPCClientIdentity,
         deploymentRun: DeploymentRunIdentity, localLeaseID: UUID,
         interfaceBinding: IPv4InterfaceBinding, httpPort: Int,
         firmware: FirmwareMode, stopGeneration: UInt64, maximumRuntimeSeconds: Int) {
        self.sessionID = sessionID; self.owner = owner; self.deploymentRun = deploymentRun
        self.localLeaseID = localLeaseID; self.interfaceBinding = interfaceBinding
        self.httpPort = httpPort; self.firmware = firmware
        self.stopGeneration = stopGeneration; self.maximumRuntimeSeconds = maximumRuntimeSeconds
    }
}

public struct LocalTestBootCapabilities: Sendable, Equatable {
    public let availableFirmware: Set<FirmwareMode>
    public let reasonsByFirmware: [FirmwareMode: String]
    public let observedAt: Date
    public init(availableFirmware: Set<FirmwareMode>, reasonsByFirmware: [FirmwareMode: String],
                observedAt: Date = Date()) {
        self.availableFirmware = availableFirmware
        self.reasonsByFirmware = reasonsByFirmware; self.observedAt = observedAt
    }
    public static func unavailable(_ reason: String) -> Self {
        Self(availableFirmware: [], reasonsByFirmware: [.legacyBIOS: reason, .uefiX64: reason])
    }
}

public struct LocalTestClientAuthorityChecks: Sendable {
    public let validate: @Sendable () async throws -> Void
    public let activateScope: @Sendable (LocalTestClientBridgeGrant, LocalTestClientBridgeStatus) async throws -> Void
    public let revokeScope: @Sendable (UUID) async -> Void
    public init(validate: @escaping @Sendable () async throws -> Void,
                activateScope: @escaping @Sendable (LocalTestClientBridgeGrant, LocalTestClientBridgeStatus) async throws -> Void,
                revokeScope: @escaping @Sendable (UUID) async -> Void) {
        self.validate = validate; self.activateScope = activateScope; self.revokeScope = revokeScope
    }
}

public protocol LocalTestClientLaunching: Sendable {
    func launch(payload: DaemonTestClientLaunchPayload, authority: ValidatedLocalTestClientAuthority,
                checks: LocalTestClientAuthorityChecks) async throws -> TestClientStatus
    func stop(reason: String) async throws -> TestClientStatus
    func status() async -> TestClientStatus
    func capabilities() async -> LocalTestBootCapabilities
}

/// Network scope installed only by an authenticated active-peer response.
/// The actual HTTP socket peer is resolved independently; there is no input IP.
struct OwnedLocalTestClientScope: Sendable, Equatable {
    let authority: LocalTestClientScopeIdentity
    let bridgeID: UUID
    let runnerLeaseID: UUID
    let helperLifecycleGeneration: UInt64
    let canonicalMAC: String
    let physicalClientIdentity: LocalTestClientProcessIdentity
    let hardDeadline: Date
}

struct LocalTestClientScopeIdentity: Sendable, Equatable {
    let sessionID: UUID
    let owner: DaemonXPCClientIdentity
    let deploymentRun: DeploymentRunIdentity
    let localLeaseID: UUID
    let interfaceBinding: IPv4InterfaceBinding
    let httpPort: Int
    let stopGeneration: UInt64
    init(_ value: ValidatedLocalTestClientAuthority) {
        sessionID = value.sessionID; owner = value.owner; deploymentRun = value.deploymentRun
        localLeaseID = value.localLeaseID; interfaceBinding = value.interfaceBinding
        httpPort = value.httpPort; stopGeneration = value.stopGeneration
    }
}
