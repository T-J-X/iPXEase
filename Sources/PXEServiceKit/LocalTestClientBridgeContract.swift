import Darwin
import Foundation
import PXECore

// All caller paths below are identity assertions for an unprivileged process.
// They are never authority for privileged file access or execution.
public struct LocalTestClientNetworkBinding: Codable, Sendable, Equatable {
    public let interfaceName: String
    public let address: String
    public let network: String
    public let netmask: String
    public let prefixLength: Int
    public let httpPort: Int

    public init(interfaceName: String, address: String, network: String, netmask: String,
                prefixLength: Int, httpPort: Int) {
        self.interfaceName = interfaceName; self.address = address; self.network = network
        self.netmask = netmask; self.prefixLength = prefixLength; self.httpPort = httpPort
    }

    public init(binding: IPv4InterfaceBinding, httpPort: Int) {
        self.init(interfaceName: binding.interfaceName, address: binding.address,
                  network: binding.network, netmask: binding.netmask,
                  prefixLength: binding.prefixLength, httpPort: httpPort)
    }

    public var interfaceBinding: IPv4InterfaceBinding {
        IPv4InterfaceBinding(interfaceName: interfaceName, address: address, network: network,
                             netmask: netmask, prefixLength: prefixLength)
    }

    public func validate() throws {
        try LocalTestBridgeValidation.interface(interfaceName)
        guard let addressValue = LocalTestBridgeValidation.ipv4(address),
              let networkValue = LocalTestBridgeValidation.ipv4(network),
              let mask = LocalTestBridgeValidation.ipv4(netmask),
              (1...30).contains(prefixLength), mask.nonzeroBitCount == prefixLength,
              mask == UInt32.max << (32 - prefixLength),
              addressValue & mask == networkValue,
              addressValue != networkValue, addressValue != networkValue | ~mask,
              (1...65_535).contains(httpPort) else {
            throw ServiceError.invalidConfiguration("The Test Boot network binding is invalid.")
        }
    }
}

public struct LocalTestClientBridgeCapabilitiesRequest: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let interfaceName: String
    public let address: String
    public init(schemaVersion: Int = 1, interfaceName: String, address: String) {
        self.schemaVersion = schemaVersion; self.interfaceName = interfaceName; self.address = address
    }
    public func validate() throws {
        try LocalTestBridgeValidation.schema(schemaVersion)
        try LocalTestBridgeValidation.interface(interfaceName)
        guard LocalTestBridgeValidation.ipv4(address) != nil else {
            throw ServiceError.invalidConfiguration("The Test Boot address is invalid.")
        }
    }
}

public struct LocalTestClientBridgeCapabilities: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let supported: Bool
    public let availableInterfaces: [String]
    public let reason: String?
    public let observedAt: Date
    public init(schemaVersion: Int = 1, supported: Bool, availableInterfaces: [String],
                reason: String? = nil, observedAt: Date = Date()) {
        self.schemaVersion = schemaVersion; self.supported = supported
        self.availableInterfaces = availableInterfaces; self.reason = reason; self.observedAt = observedAt
    }
    public func validate() throws {
        try LocalTestBridgeValidation.schema(schemaVersion)
        guard availableInterfaces.count <= 64, Set(availableInterfaces).count == availableInterfaces.count,
              (reason?.utf8.count ?? 0) <= 512, observedAt.timeIntervalSince1970.isFinite else {
            throw ServiceError.invalidConfiguration("The Test Boot capability response is invalid.")
        }
        for name in availableInterfaces { try LocalTestBridgeValidation.interface(name) }
    }
}

public struct LocalTestClientBridgePrepareRequest: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let sessionID: UUID
    public let deploymentRun: DeploymentRunIdentity
    public let network: LocalTestClientNetworkBinding
    public let firmware: FirmwareMode
    public let maximumRuntimeSeconds: Int
    public let providerID: String
    public let expectedQEMUExecutablePath: String
    public let expectedQEMUCodeDirectoryHashHex: String
    public let expectedQEMUArchitecture: String
    public init(schemaVersion: Int = 1, sessionID: UUID, deploymentRun: DeploymentRunIdentity,
                network: LocalTestClientNetworkBinding, firmware: FirmwareMode,
                maximumRuntimeSeconds: Int, providerID: String, expectedQEMUExecutablePath: String,
                expectedQEMUCodeDirectoryHashHex: String, expectedQEMUArchitecture: String) {
        self.schemaVersion = schemaVersion; self.sessionID = sessionID; self.deploymentRun = deploymentRun
        self.network = network; self.firmware = firmware; self.maximumRuntimeSeconds = maximumRuntimeSeconds
        self.providerID = providerID; self.expectedQEMUExecutablePath = expectedQEMUExecutablePath
        self.expectedQEMUCodeDirectoryHashHex = expectedQEMUCodeDirectoryHashHex
        self.expectedQEMUArchitecture = expectedQEMUArchitecture
    }
    public func validate() throws {
        try LocalTestBridgeValidation.schema(schemaVersion); try network.validate()
        try LocalTestBridgeValidation.deployment(deploymentRun)
        guard (5...14_400).contains(maximumRuntimeSeconds),
              LocalTestBridgeValidation.hex(providerID, count: 64),
              (LocalTestBridgeValidation.hex(expectedQEMUCodeDirectoryHashHex, count: 40)
                || LocalTestBridgeValidation.hex(expectedQEMUCodeDirectoryHashHex, count: 64)),
              ["arm64", "x86_64"].contains(expectedQEMUArchitecture),
              LocalTestBridgeValidation.comparisonPath(expectedQEMUExecutablePath) else {
            throw ServiceError.invalidConfiguration("The Test Boot provider assertion or runtime is invalid.")
        }
    }
}

public struct LocalTestClientProcessIdentity: Codable, Sendable, Equatable {
    public let processIdentifier: Int32
    public let parentProcessIdentifier: Int32
    public let effectiveUserIdentifier: UInt32
    public let startTimeSeconds: UInt64
    public let startTimeMicroseconds: UInt64
    public let executablePath: String
    public init(processIdentifier: Int32, parentProcessIdentifier: Int32,
                effectiveUserIdentifier: UInt32, startTimeSeconds: UInt64,
                startTimeMicroseconds: UInt64, executablePath: String) {
        self.processIdentifier = processIdentifier; self.parentProcessIdentifier = parentProcessIdentifier
        self.effectiveUserIdentifier = effectiveUserIdentifier; self.startTimeSeconds = startTimeSeconds
        self.startTimeMicroseconds = startTimeMicroseconds; self.executablePath = executablePath
    }
    public func validate() throws {
        guard processIdentifier > 1, parentProcessIdentifier >= 1, effectiveUserIdentifier > 0,
              startTimeSeconds > 0, startTimeMicroseconds < 1_000_000,
              LocalTestBridgeValidation.comparisonPath(executablePath) else {
            throw ServiceError.invalidConfiguration("The Test Boot process identity is invalid.")
        }
    }
    public func hasSameBirth(as other: Self) -> Bool {
        processIdentifier == other.processIdentifier && effectiveUserIdentifier == other.effectiveUserIdentifier
            && startTimeSeconds == other.startTimeSeconds && startTimeMicroseconds == other.startTimeMicroseconds
    }
}

public struct LocalTestClientBridgeGrant: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let sessionID: UUID
    public let bridgeID: UUID
    public let launchNonce: UUID
    public let deploymentRun: DeploymentRunIdentity
    public let network: LocalTestClientNetworkBinding
    public let runnerInstanceID: UUID
    public let runnerLeaseID: UUID
    public let lifecycleGeneration: UInt64
    public let canonicalMAC: String
    public let endpointPath: String
    public let maximumFrameBytes: Int
    public let expiresAt: Date
    public init(schemaVersion: Int = 1, sessionID: UUID, bridgeID: UUID, launchNonce: UUID,
                deploymentRun: DeploymentRunIdentity, network: LocalTestClientNetworkBinding,
                runnerInstanceID: UUID, runnerLeaseID: UUID, lifecycleGeneration: UInt64,
                canonicalMAC: String, endpointPath: String, maximumFrameBytes: Int, expiresAt: Date) {
        self.schemaVersion = schemaVersion; self.sessionID = sessionID; self.bridgeID = bridgeID
        self.launchNonce = launchNonce; self.deploymentRun = deploymentRun; self.network = network
        self.runnerInstanceID = runnerInstanceID; self.runnerLeaseID = runnerLeaseID
        self.lifecycleGeneration = lifecycleGeneration; self.canonicalMAC = canonicalMAC
        self.endpointPath = endpointPath; self.maximumFrameBytes = maximumFrameBytes; self.expiresAt = expiresAt
    }
    public func validate() throws {
        try LocalTestBridgeValidation.schema(schemaVersion); try network.validate()
        try LocalTestBridgeValidation.deployment(deploymentRun)
        guard LocalTestBridgeValidation.mac(canonicalMAC) != nil, (14...65_536).contains(maximumFrameBytes),
              endpointPath == "/private/tmp/IPXease-LocalTestBridge-\(bridgeID.uuidString)/ethernet.sock",
              expiresAt.timeIntervalSince1970.isFinite else {
            throw ServiceError.invalidConfiguration("The Test Boot bridge grant is invalid.")
        }
    }
}

public enum LocalTestClientBridgeRegistrationStage: String, Codable, Sendable, Equatable {
    case gatedChild
    case activePeer
}

public struct LocalTestClientBridgeRegisterRequest: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let sessionID: UUID
    public let bridgeID: UUID
    public let launchNonce: UUID
    public let stage: LocalTestClientBridgeRegistrationStage
    public let guardianPID: Int32
    public let qemuPID: Int32
    public init(schemaVersion: Int = 1, sessionID: UUID, bridgeID: UUID, launchNonce: UUID,
                stage: LocalTestClientBridgeRegistrationStage, guardianPID: Int32, qemuPID: Int32) {
        self.schemaVersion = schemaVersion; self.sessionID = sessionID; self.bridgeID = bridgeID
        self.launchNonce = launchNonce; self.stage = stage; self.guardianPID = guardianPID; self.qemuPID = qemuPID
    }
    public func validate() throws {
        try LocalTestBridgeValidation.schema(schemaVersion)
        guard guardianPID > 1, qemuPID > 1, guardianPID != qemuPID else {
            throw ServiceError.invalidConfiguration("The Test Boot registration PID chain is invalid.")
        }
    }
}

public struct LocalTestClientBridgeReference: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let sessionID: UUID
    public let bridgeID: UUID?
    public init(schemaVersion: Int = 1, sessionID: UUID, bridgeID: UUID? = nil) {
        self.schemaVersion = schemaVersion; self.sessionID = sessionID; self.bridgeID = bridgeID
    }
    public func validate() throws { try LocalTestBridgeValidation.schema(schemaVersion) }
}

public enum LocalTestClientBridgeState: String, Codable, Sendable, Equatable {
    case preparing, awaitingClient, gatedChild, active, stopping, stopped, cleanupFailed
}

public struct LocalTestClientBridgeStatus: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let sessionID: UUID
    public let bridgeID: UUID?
    public let launchNonce: UUID?
    public let state: LocalTestClientBridgeState
    public let originalGUIIdentity: LocalTestClientProcessIdentity?
    public let supervisorIdentity: LocalTestClientProcessIdentity?
    public let physicalClientIdentity: LocalTestClientProcessIdentity?
    public let runnerLeaseExpiresAt: Date?
    public let lastError: String?
    public let observedAt: Date
    public init(schemaVersion: Int = 1, sessionID: UUID, bridgeID: UUID?, launchNonce: UUID? = nil,
                state: LocalTestClientBridgeState, originalGUIIdentity: LocalTestClientProcessIdentity? = nil,
                supervisorIdentity: LocalTestClientProcessIdentity? = nil,
                physicalClientIdentity: LocalTestClientProcessIdentity? = nil,
                runnerLeaseExpiresAt: Date? = nil, lastError: String? = nil, observedAt: Date = Date()) {
        self.schemaVersion = schemaVersion; self.sessionID = sessionID; self.bridgeID = bridgeID
        self.launchNonce = launchNonce; self.state = state; self.originalGUIIdentity = originalGUIIdentity
        self.supervisorIdentity = supervisorIdentity; self.physicalClientIdentity = physicalClientIdentity
        self.runnerLeaseExpiresAt = runnerLeaseExpiresAt; self.lastError = lastError; self.observedAt = observedAt
    }
    public func validate() throws {
        try LocalTestBridgeValidation.schema(schemaVersion)
        try originalGUIIdentity?.validate(); try supervisorIdentity?.validate(); try physicalClientIdentity?.validate()
        guard (lastError?.utf8.count ?? 0) <= 512, observedAt.timeIntervalSince1970.isFinite,
              runnerLeaseExpiresAt?.timeIntervalSince1970.isFinite != false else {
            throw ServiceError.invalidConfiguration("The Test Boot status is invalid.")
        }
        if state == .active || state == .gatedChild {
            guard bridgeID != nil, launchNonce != nil, let gui = originalGUIIdentity,
                  let guardian = supervisorIdentity, let child = physicalClientIdentity,
                  guardian.parentProcessIdentifier == gui.processIdentifier,
                  child.parentProcessIdentifier == guardian.processIdentifier,
                  guardian.effectiveUserIdentifier == gui.effectiveUserIdentifier,
                  child.effectiveUserIdentifier == gui.effectiveUserIdentifier else {
                throw ServiceError.invalidConfiguration("The Test Boot active status has no exact process chain.")
            }
        }
    }
}

enum LocalTestBridgeValidation {
    static func schema(_ version: Int) throws {
        guard version == 1 else { throw ServiceError.invalidConfiguration("Unsupported Test Boot bridge schema.") }
    }
    static func interface(_ name: String) throws {
        guard name.wholeMatch(of: /^[A-Za-z0-9][A-Za-z0-9_.-]{0,31}$/) != nil else {
            throw ServiceError.invalidConfiguration("The Test Boot interface name is invalid.")
        }
    }
    static func deployment(_ run: DeploymentRunIdentity) throws {
        guard run.schemaVersion == 1, run.publicationGenerationID != nil, run.catalogRevision != nil else {
            throw ServiceError.invalidConfiguration("Test Boot requires a complete immutable deployment identity.")
        }
    }
    static func hex(_ value: String, count: Int) -> Bool {
        value.utf8.count == count && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
    static func comparisonPath(_ path: String) -> Bool {
        LocalTestClientPathValidation.absolute(path)
    }
    static func ipv4(_ value: String) -> UInt32? {
        var address = in_addr()
        guard value.withCString({ inet_pton(AF_INET, $0, &address) }) == 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        _ = inet_ntop(AF_INET, &address, &buffer, socklen_t(buffer.count))
        guard value.utf8.elementsEqual(buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }) else { return nil }
        return UInt32(bigEndian: address.s_addr)
    }
    static func mac(_ value: String) -> [UInt8]? {
        let parts = value.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 6 else { return nil }
        var bytes: [UInt8] = []
        for part in parts {
            guard part.count == 2, let byte = UInt8(part, radix: 16),
                  part == Substring(String(format: "%02x", byte)) else { return nil }
            bytes.append(byte)
        }
        guard bytes[0] & 1 == 0, bytes.contains(where: { $0 != 0 }) else { return nil }
        return bytes
    }
}
