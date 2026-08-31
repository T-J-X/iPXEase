import Darwin
import Foundation
import OSLog
import PXECore

protocol WindowsSMBServiceControlling: Sendable {
    func acquire(
        sessionID: UUID,
        serverAddress: IPv4Address,
        persistInitialSnapshot: @Sendable (MacOSSMBServiceSnapshot) throws -> Void
    ) async throws
    func release(sessionID: UUID) async throws
    func reconcileOrphanedState(_ snapshot: MacOSSMBServiceSnapshot) async throws
}

protocol WindowsSMBTCPPortProbing: Sendable {
    func canConnect(address: String, port: UInt16) async -> Bool
}

enum MacOSSMBServiceDisabledState: String, Codable, Equatable, Sendable {
    case disabled
    case enabled
}

struct MacOSSMBServiceSnapshot: Codable, Equatable, Sendable {
    let wasLoaded: Bool
    let disabledState: MacOSSMBServiceDisabledState
}

/// Root-helper ownership for Apple's native SMB2/3 server.
///
/// PXEase does not implement SMB itself. It activates the signed macOS smbd
/// launch daemon for the bounded lifetime of authenticated Windows sessions,
/// proves port 445 on loopback and the selected LAN address, and restores the
/// exact effective launchd state after the final lease is released.
actor MacOSSMBServiceController: WindowsSMBServiceControlling {
    private static let serviceLabel = "system/com.apple.smbd"
    private static let serviceName = "com.apple.smbd"
    private static let logger = Logger(
        subsystem: "dev.pxestudio.smb",
        category: "native-service"
    )

    private let runner: any CommandRunning
    private let portProbe: any WindowsSMBTCPPortProbing
    private let launchctl: URL
    private let servicePropertyList: URL
    private let sysadminctl: URL
    private let effectiveUserID: UInt32
    private let readinessAttempts: Int
    private let readinessDelay: Duration
    private var sessionIDs: Set<UUID> = []
    private var initialSnapshot: MacOSSMBServiceSnapshot?

    init(
        runner: any CommandRunning = FoundationCommandRunner(),
        portProbe: any WindowsSMBTCPPortProbing = MacOSSMBTCPPortProbe(),
        launchctl: URL = URL(fileURLWithPath: "/bin/launchctl"),
        servicePropertyList: URL = URL(
            fileURLWithPath: "/System/Library/LaunchDaemons/com.apple.smbd.plist"
        ),
        sysadminctl: URL = URL(fileURLWithPath: "/usr/sbin/sysadminctl"),
        effectiveUserID: UInt32 = geteuid(),
        readinessAttempts: Int = 40,
        readinessDelay: Duration = .milliseconds(125)
    ) {
        self.runner = runner
        self.portProbe = portProbe
        self.launchctl = launchctl
        self.servicePropertyList = servicePropertyList
        self.sysadminctl = sysadminctl
        self.effectiveUserID = effectiveUserID
        self.readinessAttempts = max(1, readinessAttempts)
        self.readinessDelay = readinessDelay
    }

    func acquire(
        sessionID: UUID,
        serverAddress: IPv4Address,
        persistInitialSnapshot: @Sendable (MacOSSMBServiceSnapshot) throws -> Void
    ) async throws {
        guard effectiveUserID == 0,
              sessionID != PXECoreContractIdentifiers.zeroUUID else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        if sessionIDs.contains(sessionID) { return }

        try await verifyGuestAccountDisabled()
        if initialSnapshot != nil {
            guard await waitUntilReady(serverAddress: serverAddress) else {
                throw WindowsSMBPreparationFailure(stage: .smbServiceReadiness)
            }
            sessionIDs.insert(sessionID)
            return
        }

        let snapshot = try await currentSnapshot()
        try persistInitialSnapshot(snapshot)
        initialSnapshot = snapshot
        do {
            if !snapshot.wasLoaded {
                try await requireCommand(["enable", Self.serviceLabel])
                let bootstrap = try await run([
                    "bootstrap", "system", servicePropertyList.path,
                ])
                if bootstrap.status != 0, !(try await isLoaded()) {
                    throw WindowsSMBPreparationFailure(stage: .smbServiceActivation)
                }
                try await requireCommand(["kickstart", "-k", Self.serviceLabel])
            }
            guard await waitUntilReady(serverAddress: serverAddress) else {
                throw WindowsSMBPreparationFailure(stage: .smbServiceReadiness)
            }
            sessionIDs.insert(sessionID)
            Self.logger.notice(
                "native SMB service lease acquired startedByPXEase=\(!snapshot.wasLoaded, privacy: .public)"
            )
        } catch {
            do {
                try await restore(snapshot)
                initialSnapshot = nil
            } catch {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            if let failure = error as? WindowsSMBPreparationFailure { throw failure }
            throw WindowsSMBPreparationFailure(stage: .smbServiceActivation)
        }
    }

    func release(sessionID: UUID) async throws {
        sessionIDs.remove(sessionID)
        guard sessionIDs.isEmpty, let snapshot = initialSnapshot else { return }
        try await restore(snapshot)
        initialSnapshot = nil
        Self.logger.notice("native SMB service lease released and prior launchd state restored")
    }

    func activeLeaseCount() -> Int { sessionIDs.count }

    /// Restores only a journaled PXEase lease. A pre-existing loaded service was
    /// never owned by PXEase, so recovery verifies that state rather than
    /// starting or stopping it on the user's behalf.
    func reconcileOrphanedState(_ snapshot: MacOSSMBServiceSnapshot) async throws {
        guard effectiveUserID == 0,
              sessionIDs.isEmpty,
              initialSnapshot == nil || initialSnapshot == snapshot else {
            throw WindowsSMBSessionAdmissionFailure.providerUnavailable
        }
        try await restore(snapshot)
        initialSnapshot = nil
    }

    private func currentSnapshot() async throws -> MacOSSMBServiceSnapshot {
        MacOSSMBServiceSnapshot(
            wasLoaded: try await isLoaded(),
            disabledState: try await disabledState()
        )
    }

    private func isLoaded() async throws -> Bool {
        try await run(["print", Self.serviceLabel]).status == 0
    }

    private func disabledState() async throws -> MacOSSMBServiceDisabledState {
        let result = try await run(["print-disabled", "system"])
        guard result.status == 0,
              let state = Self.parseDisabledState(
                  String(decoding: result.standardOutput + result.standardError, as: UTF8.self)
              ) else {
            throw WindowsSMBPreparationFailure(stage: .smbServiceActivation)
        }
        return state
    }

    private func verifyGuestAccountDisabled() async throws {
        let result = try await runner.run(
            executable: sysadminctl,
            arguments: ["-guestAccount", "status"],
            timeout: .seconds(10)
        )
        let output = String(
            decoding: result.standardOutput + result.standardError,
            as: UTF8.self
        ).lowercased()
        guard result.status == 0, output.contains("guest account disabled") else {
            throw WindowsSMBPreparationFailure(stage: .hostGuestAccessValidation)
        }
    }

    private func waitUntilReady(serverAddress: IPv4Address) async -> Bool {
        for attempt in 0..<readinessAttempts {
            let loopbackReady = await portProbe.canConnect(address: "127.0.0.1", port: 445)
            let interfaceReady: Bool
            if serverAddress.rawValue == "127.0.0.1" {
                interfaceReady = true
            } else {
                interfaceReady = await portProbe.canConnect(
                    address: serverAddress.rawValue,
                    port: 445
                )
            }
            if loopbackReady, interfaceReady { return true }
            if attempt + 1 < readinessAttempts {
                try? await Task.sleep(for: readinessDelay)
            }
        }
        return false
    }

    private func restore(_ snapshot: MacOSSMBServiceSnapshot) async throws {
        if snapshot.wasLoaded {
            guard try await isLoaded(),
                  try await disabledState() == snapshot.disabledState else {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
            return
        }

        if try await isLoaded() {
            let bootout = try await run(["bootout", Self.serviceLabel])
            if bootout.status != 0, try await isLoaded() {
                throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
            }
        }
        if try await disabledState() != snapshot.disabledState {
            let restoreVerb = snapshot.disabledState == .disabled ? "disable" : "enable"
            try await requireCommand([restoreVerb, Self.serviceLabel])
        }
        guard try await disabledState() == snapshot.disabledState,
              !(try await isLoaded()) else {
            throw WindowsSMBSessionAdmissionFailure.cleanupIncomplete
        }
    }

    private func requireCommand(_ arguments: [String]) async throws {
        let result = try await run(arguments)
        guard result.status == 0 else {
            throw WindowsSMBPreparationFailure(stage: .smbServiceActivation)
        }
    }

    private func run(_ arguments: [String]) async throws -> CommandResult {
        try await runner.run(
            executable: launchctl,
            arguments: arguments,
            timeout: .seconds(15)
        )
    }

    static func parseDisabledState(_ output: String) -> MacOSSMBServiceDisabledState? {
        guard let line = output.split(separator: "\n").first(where: {
            $0.contains(Self.serviceName)
        }) else { return nil }
        let normalized = line.lowercased()
        if normalized.contains("=> disabled") || normalized.contains("=> true") {
            return .disabled
        }
        if normalized.contains("=> enabled") || normalized.contains("=> false") {
            return .enabled
        }
        return nil
    }
}

struct MacOSSMBTCPPortProbe: WindowsSMBTCPPortProbing {
    func canConnect(address: String, port: UInt16) async -> Bool {
        let descriptor = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { Darwin.close(descriptor) }

        var socketAddress = sockaddr_in()
        socketAddress.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        socketAddress.sin_family = sa_family_t(AF_INET)
        socketAddress.sin_port = port.bigEndian
        guard address.withCString({
            inet_pton(AF_INET, $0, &socketAddress.sin_addr)
        }) == 1 else { return false }

        let existingFlags = fcntl(descriptor, F_GETFL, 0)
        guard existingFlags >= 0,
              fcntl(descriptor, F_SETFL, existingFlags | O_NONBLOCK) == 0 else {
            return false
        }
        let connected = withUnsafePointer(to: &socketAddress) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(
                    descriptor,
                    $0,
                    socklen_t(MemoryLayout<sockaddr_in>.size)
                )
            }
        }
        if connected == 0 { return true }
        guard errno == EINPROGRESS else { return false }

        var pollDescriptor = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
        guard Darwin.poll(&pollDescriptor, 1, 250) > 0 else { return false }
        var socketError: Int32 = 0
        var optionLength = socklen_t(MemoryLayout<Int32>.size)
        guard getsockopt(
            descriptor,
            SOL_SOCKET,
            SO_ERROR,
            &socketError,
            &optionLength
        ) == 0 else { return false }
        return socketError == 0
    }
}
