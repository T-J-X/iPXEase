import Darwin
import Dispatch
import Foundation
import PXECore

public struct ProxyDHCPConfiguration: Codable, Sendable, Equatable {
    public var interfaceName: String
    public var subnetNetwork: String
    public var subnetMask: String
    public var serverAddress: String
    public var httpPort: Int
    public var tftpRoot: URL
    public var biosBootstrap: String
    public var uefiBootstrap: String
    public var secureBootEnabled: Bool
    public var serviceUserName: String
    public var serviceGroupName: String
    /// Exact runtime-file owner. Privileged proxy-only composition binds this
    /// to the authenticated XPC client's numeric identity without granting
    /// dnsmasq TFTP authority; legacy full-TFTP composition uses it for file
    /// validation and otherwise retains the process-owner default.
    public var runtimeFileOwnerUserIdentifier: UInt32?
    /// The user-level data-plane lane: no privilege drop and no TFTP bind.
    public var runsWithoutPrivileges: Bool
    /// The privileged-spawn user lane: dnsmasq drops to this account.
    public var dropUserName: String?
    public var dropGroupName: String?

    public var dropsToUserAccount: (userName: String, groupName: String)? {
        guard let dropUserName, let dropGroupName else { return nil }
        return (dropUserName, dropGroupName)
    }

    public init(
        interfaceName: String,
        subnetNetwork: String,
        subnetMask: String,
        serverAddress: String,
        httpPort: Int = 8080,
        tftpRoot: URL,
        biosBootstrap: String = "undionly.kpxe",
        uefiBootstrap: String = "snponly-unsigned.efi",
        secureBootEnabled: Bool = false,
        serviceUserName: String = ServiceIdentity.accountName,
        serviceGroupName: String = ServiceIdentity.accountName,
        runtimeFileOwnerUserIdentifier: UInt32? = nil,
        runsWithoutPrivileges: Bool = false,
        dropsToUserAccount: (userName: String, groupName: String)? = nil
    ) {
        self.interfaceName = interfaceName
        self.subnetNetwork = subnetNetwork
        self.subnetMask = subnetMask
        self.serverAddress = serverAddress
        self.httpPort = httpPort
        self.tftpRoot = tftpRoot
        self.biosBootstrap = biosBootstrap
        self.uefiBootstrap = uefiBootstrap
        self.secureBootEnabled = secureBootEnabled
        self.serviceUserName = serviceUserName
        self.serviceGroupName = serviceGroupName
        self.runtimeFileOwnerUserIdentifier = runtimeFileOwnerUserIdentifier
        self.runsWithoutPrivileges = runsWithoutPrivileges
        self.dropUserName = dropsToUserAccount?.userName
        self.dropGroupName = dropsToUserAccount?.groupName
    }

    private enum CodingKeys: String, CodingKey {
        case interfaceName, subnetNetwork, subnetMask, serverAddress, httpPort, tftpRoot
        case biosBootstrap, uefiBootstrap, secureBootEnabled, serviceUserName, serviceGroupName
        case runtimeFileOwnerUserIdentifier
        case runsWithoutPrivileges, dropUserName, dropGroupName
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let dropUserName = try values.decodeIfPresent(
            String.self,
            forKey: .dropUserName
        )
        let dropGroupName = try values.decodeIfPresent(
            String.self,
            forKey: .dropGroupName
        )
        guard (dropUserName == nil) == (dropGroupName == nil) else {
            throw DecodingError.dataCorruptedError(
                forKey: dropUserName == nil ? .dropGroupName : .dropUserName,
                in: values,
                debugDescription: "A dnsmasq privilege drop requires both the exact user and group."
            )
        }
        let dropAccount: (userName: String, groupName: String)?
        if let dropUserName, let dropGroupName {
            dropAccount = (dropUserName, dropGroupName)
        } else {
            dropAccount = nil
        }
        self.init(
            interfaceName: try values.decode(String.self, forKey: .interfaceName),
            subnetNetwork: try values.decode(String.self, forKey: .subnetNetwork),
            subnetMask: try values.decode(String.self, forKey: .subnetMask),
            serverAddress: try values.decode(String.self, forKey: .serverAddress),
            httpPort: try values.decodeIfPresent(Int.self, forKey: .httpPort) ?? 8080,
            tftpRoot: try values.decode(URL.self, forKey: .tftpRoot),
            biosBootstrap: try values.decodeIfPresent(String.self, forKey: .biosBootstrap) ?? "undionly.kpxe",
            uefiBootstrap: try values.decodeIfPresent(String.self, forKey: .uefiBootstrap) ?? "snponly-unsigned.efi",
            secureBootEnabled: try values.decodeIfPresent(Bool.self, forKey: .secureBootEnabled) ?? false,
            serviceUserName: try values.decodeIfPresent(String.self, forKey: .serviceUserName) ?? ServiceIdentity.accountName,
            serviceGroupName: try values.decodeIfPresent(String.self, forKey: .serviceGroupName) ?? ServiceIdentity.accountName,
            runtimeFileOwnerUserIdentifier: try values.decodeIfPresent(
                UInt32.self,
                forKey: .runtimeFileOwnerUserIdentifier
            ),
            runsWithoutPrivileges: try values.decodeIfPresent(Bool.self, forKey: .runsWithoutPrivileges) ?? false,
            dropsToUserAccount: dropAccount
        )
    }

    public func renderedDNSMasqConfiguration() throws -> String {
        let secureBootFilenames = ["shimx64.efi", "ipxe.efi", "ipxe-signed.efi"]
        guard !secureBootEnabled,
              !secureBootFilenames.contains(uefiBootstrap.lowercased()) else {
            throw ServiceError.invalidConfiguration(
                "Secure Boot bootstraps are disabled: the bundled iPXE 2.0.0 CA-2011 chain still requires compatible firmware db/dbx and complete Q2 payload evidence."
            )
        }
        let prefixLength = try Self.prefixLength(for: subnetMask)
        let core = try PXECore.DNSMasqProxyConfiguration(
            interfaceName: interfaceName,
            subnet: PXECore.IPv4Subnet(
                networkAddress: PXECore.IPv4Address(subnetNetwork),
                prefixLength: prefixLength
            ),
            serverAddress: PXECore.IPv4Address(serverAddress),
            tftpRootPath: tftpRoot.standardizedFileURL.path,
            httpPort: httpPort,
            biosBootstrap: PXECore.ManagedRelativePath(biosBootstrap),
            uefiBootstrap: PXECore.ManagedRelativePath(uefiBootstrap),
            menuScript: PXECore.ManagedRelativePath("boot/menu.ipxe"),
            pxeServiceName: "IPXease",
            logDHCP: true,
            serviceUserName: runsWithoutPrivileges ? "" : serviceUserName,
            serviceGroupName: runsWithoutPrivileges ? "" : serviceGroupName,
            runsWithoutPrivileges: runsWithoutPrivileges,
            dropsToUserAccount: dropsToUserAccount
        )
        return PXECore.DNSMasqConfigRenderer.render(core)
    }

    private static func prefixLength(for mask: String) throws -> Int {
        var address = in_addr()
        guard mask.withCString({ inet_pton(AF_INET, $0, &address) }) == 1 else {
            throw ServiceError.invalidConfiguration("ProxyDHCP requires a numeric contiguous IPv4 subnet mask.")
        }
        let value = UInt32(bigEndian: address.s_addr)
        let inverted = ~value
        guard inverted & (inverted &+ 1) == 0 else {
            throw ServiceError.invalidConfiguration("ProxyDHCP requires a contiguous IPv4 subnet mask.")
        }
        return value.nonzeroBitCount
    }
}

public struct DNSMasqPreflightResult: Sendable, Equatable {
    public var renderedConfiguration: String
    public var versionOutput: String

    public init(renderedConfiguration: String, versionOutput: String) {
        self.renderedConfiguration = renderedConfiguration
        self.versionOutput = versionOutput
    }
}

private final class BoundedDNSMasqOutputIngress: @unchecked Sendable {
    private static let maximumChunkByteCount = 16 * 1_024
    private let continuation: AsyncStream<Data>.Continuation
    private let lock = NSLock()
    private var droppedChunkCount = 0

    init(continuation: AsyncStream<Data>.Continuation) {
        self.continuation = continuation
    }

    func yield(_ data: Data) {
        let bounded: Data
        if data.count > Self.maximumChunkByteCount {
            bounded = Data(data.suffix(Self.maximumChunkByteCount))
            lock.withLock { droppedChunkCount += 1 }
        } else {
            bounded = data
        }
        if case .dropped = continuation.yield(bounded) {
            lock.withLock { droppedChunkCount += 1 }
        }
    }

    func takeDroppedChunkCount() -> Int {
        lock.withLock {
            defer { droppedChunkCount = 0 }
            return droppedChunkCount
        }
    }

    func finish() {
        continuation.finish()
    }
}

struct DNSMasqOutputFramer: Sendable {
    static let maximumPendingByteCount = 64 * 1_024
    private var pending = Data()
    private var discardingUntilNewline = false

    mutating func ingest(_ data: Data, streamLoss: Bool = false) -> [String] {
        var outputs = [String]()
        var data = data
        if streamLoss {
            pending.removeAll(keepingCapacity: true)
            discardingUntilNewline = true
            outputs.append("[dnsmasq output dropped before redaction]\n")
        }
        if discardingUntilNewline {
            guard let newline = data.firstIndex(of: 0x0A) else { return outputs }
            data = Data(data[data.index(after: newline)...])
            discardingUntilNewline = false
        }
        pending.append(data)
        if let newline = pending.lastIndex(of: 0x0A) {
            let end = pending.index(after: newline)
            outputs.append(String(decoding: pending[..<end], as: UTF8.self))
            pending.removeSubrange(..<end)
        }
        if pending.count > Self.maximumPendingByteCount {
            pending.removeAll(keepingCapacity: true)
            discardingUntilNewline = true
            outputs.append("[oversized dnsmasq output line dropped before redaction]\n")
        }
        return outputs
    }

    mutating func finish(streamLoss: Bool = false) -> [String] {
        var outputs = streamLoss ? ["[dnsmasq output dropped before redaction]\n"] : []
        if !discardingUntilNewline, !pending.isEmpty {
            outputs.append(String(decoding: pending, as: UTF8.self))
        }
        pending.removeAll(keepingCapacity: false)
        discardingUntilNewline = false
        return outputs
    }
}

public actor DNSMasqSupervisor {
    public let executableURL: URL
    public let configurationURL: URL
    /// The system default lease path is not available to a bundled daemon
    /// after it drops to `_pxestudio`; callers provide a managed path instead.
    public let leaseFileURL: URL?
    private let runner: any CommandRunning
    private let ownershipLedgerURL: URL?
    private let logSink: PrivateBoundedLogSink?
    private let observationHandler: (@Sendable (DNSMasqRuntimeObservation) -> Void)?
    private let observationParser = DNSMasqRuntimeObservationParser()
    private var process: Process?
    private var outputPipe: Pipe?
    private var outputIngress: BoundedDNSMasqOutputIngress?
    private var outputReaderTask: Task<Void, Never>?
    private var outputDrainTask: Task<Void, Never>?
    private var outputFramer = DNSMasqOutputFramer()
    private var recentOutput = ""
    private var droppedOutputChunkCount = 0
    private var logSinkFailureCount = 0

    public init(
        executableURL: URL,
        configurationURL: URL,
        leaseFileURL: URL? = nil,
        ownershipLedgerURL: URL? = nil,
        runner: any CommandRunning = FoundationCommandRunner(),
        logSink: PrivateBoundedLogSink? = nil,
        observationHandler: (@Sendable (DNSMasqRuntimeObservation) -> Void)? = nil
    ) {
        self.executableURL = executableURL
        self.configurationURL = configurationURL
        self.leaseFileURL = leaseFileURL?.standardizedFileURL
        self.ownershipLedgerURL = ownershipLedgerURL
        self.runner = runner
        self.logSink = logSink
        self.observationHandler = observationHandler
    }

    public var isRunning: Bool { process?.isRunning == true }

    public var processIdentifier: Int32? { process?.processIdentifier }

    public func observation(at date: Date = Date()) -> SupervisedProcessObservation {
        let running = process?.isRunning == true
        return SupervisedProcessObservation(
            processIdentifier: process?.processIdentifier,
            isRunning: running,
            terminationStatus: process.flatMap { running ? nil : $0.terminationStatus },
            capturedOutput: recentOutput,
            observedAt: date
        )
    }

    /// Performs syntax and version checks only. It never opens DHCP/TFTP sockets.
    public func preflight(_ configuration: ProxyDHCPConfiguration) async throws -> DNSMasqPreflightResult {
        let rendered = try configuration.renderedDNSMasqConfiguration()
        if configuration.runsWithoutPrivileges
            || configuration.dropsToUserAccount != nil
        {
            guard !rendered.contains("enable-tftp\n"),
                  !rendered.contains("tftp-root=") else {
                throw ServiceError.invalidConfiguration(
                    "The proxy-only dnsmasq lane must not receive TFTP file authority."
                )
            }
            if configuration.dropsToUserAccount != nil {
                guard let owner = configuration.runtimeFileOwnerUserIdentifier,
                      owner > 0 else {
                    throw ServiceError.invalidConfiguration(
                        "The privileged proxy-only lane is missing its authenticated numeric owner."
                    )
                }
                guard leaseFileURL != nil else {
                    throw ServiceError.invalidConfiguration(
                        "The privileged proxy-only lane requires a managed dnsmasq lease path."
                    )
                }
            }
        } else {
            try validateRuntimeFiles(configuration)
        }
        let version = try await runner.run(executable: executableURL, arguments: ["--version"], timeout: .seconds(5))
        guard version.status == 0 else {
            throw ServiceError.commandFailed(executable: executableURL.path, status: version.status, message: version.errorString)
        }

        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxestudio-dnsmasq-\(UUID().uuidString).conf")
        defer { try? FileManager.default.removeItem(at: temporaryURL) }
        try Data(rendered.utf8).write(to: temporaryURL, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporaryURL.path)
        let validation = try await runner.run(
            executable: executableURL,
            arguments: ["--test", "--conf-file=\(temporaryURL.path)"],
            timeout: .seconds(10)
        )
        guard validation.status == 0 else {
            throw ServiceError.commandFailed(
                executable: executableURL.path,
                status: validation.status,
                message: validation.errorString
            )
        }
        return DNSMasqPreflightResult(renderedConfiguration: rendered, versionOutput: version.outputString)
    }

    /// Explicitly starts dnsmasq in the foreground. The caller is responsible for authorization.
    public func start(_ configuration: ProxyDHCPConfiguration) async throws {
        guard !isRunning else { throw ServiceError.serviceAlreadyRunning }
        if process != nil {
            await finishOutputCapture()
            if let ownershipLedgerURL { try? OwnedProcessLedger.remove(at: ownershipLedgerURL) }
            process = nil
            outputPipe = nil
        } else if outputReaderTask != nil || outputDrainTask != nil {
            await finishOutputCapture()
            outputPipe = nil
        }
        let result = try await preflight(configuration)
        try FileManager.default.createDirectory(
            at: configurationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o700],
            ofItemAtPath: configurationURL.deletingLastPathComponent().path
        )
        try Data(result.renderedConfiguration.utf8).write(to: configurationURL, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configurationURL.path)

        // dnsmasq creates the lease file itself, but it does not create its
        // parent directory. A fresh service runtime must provision that
        // managed directory before launching the dropped-privilege process;
        // otherwise startup fails with ENOENT even though preflight passed.
        if let leaseFileURL {
            let leaseDirectory = leaseFileURL.deletingLastPathComponent()
            guard leaseDirectory.path != "/",
                  leaseDirectory.path != configurationURL.deletingLastPathComponent().path else {
                throw ServiceError.invalidConfiguration(
                    "dnsmasq lease storage must use a separate managed directory."
                )
            }
            try FileManager.default.createDirectory(
                at: leaseDirectory,
                withIntermediateDirectories: true
            )
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o700],
                ofItemAtPath: leaseDirectory.path
            )
        }

        let pipe = Pipe()
        let newProcess = Process()
        let termination = ProcessTerminationLatch()
        newProcess.executableURL = executableURL
        var arguments = ["--keep-in-foreground", "--conf-file=\(configurationURL.path)", "--pid-file="]
        if let leaseFileURL {
            guard leaseFileURL.path.hasPrefix("/"),
                  leaseFileURL.path != "/",
                  leaseFileURL.path != configurationURL.path else {
                throw ServiceError.invalidConfiguration(
                    "dnsmasq lease storage must be a separate absolute managed path."
                )
            }
            arguments.append("--dhcp-leasefile=\(leaseFileURL.path)")
        }
        newProcess.arguments = arguments
        newProcess.standardOutput = pipe
        newProcess.standardError = pipe
        newProcess.terminationHandler = { _ in
            termination.signal()
        }
        recentOutput = ""
        droppedOutputChunkCount = 0
        logSinkFailureCount = 0
        outputFramer = DNSMasqOutputFramer()
        let (outputStream, continuation) = AsyncStream<Data>.makeStream(
            bufferingPolicy: .bufferingNewest(32)
        )
        let ingress = BoundedDNSMasqOutputIngress(continuation: continuation)
        outputIngress = ingress
        outputDrainTask = Task { [weak self] in
            for await data in outputStream {
                await self?.consumeOutput(data, ingress: ingress)
            }
            await self?.flushOutput(ingress: ingress)
        }
        let readingHandle = pipe.fileHandleForReading
        outputReaderTask = Task.detached {
            defer { ingress.finish() }
            while true {
                let data = readingHandle.availableData
                guard !data.isEmpty else { return }
                ingress.yield(data)
            }
        }
        do {
            try newProcess.run()
            // The child owns duplicated write descriptors after run(). Closing the
            // parent's endpoint makes EOF a reliable lifecycle boundary.
            pipe.fileHandleForWriting.closeFile()
            process = newProcess
            outputPipe = pipe
            if let ownershipLedgerURL {
                try OwnedProcessLedger.record(
                    process: newProcess,
                    role: "dnsmasq",
                    executable: executableURL,
                    at: ownershipLedgerURL
                )
            }
            // Foundation's `isRunning` observation can lag child termination
            // under the Xcode 27 app-host runner. Observe the termination event
            // directly and retain a five-second startup-stability window so
            // an exec-policy-delayed child cannot be advertised before it has
            // run and survived foreground initialization.
            let terminatedDuringStartup = await termination.wait(for: .seconds(5))
            try Task.checkCancellation()
            guard !terminatedDuringStartup,
                  !termination.hasTerminated,
                  newProcess.isRunning else {
                await finishOutputCapture()
                if let ownershipLedgerURL { try? OwnedProcessLedger.remove(at: ownershipLedgerURL) }
                process = nil
                outputPipe = nil
                throw ServiceError.commandFailed(
                    executable: executableURL.path,
                    status: newProcess.terminationStatus,
                    message: recentOutput
                )
            }
        } catch {
            var cleanupError: Error?
            if process === newProcess {
                do { try await stop(grace: .seconds(1)) }
                catch { cleanupError = error }
            }
            pipe.fileHandleForWriting.closeFile()
            await finishOutputCapture()
            if let cleanupError {
                throw ServiceError.commandFailed(
                    executable: executableURL.path,
                    status: -1,
                    message: "Startup failed: \(error.localizedDescription). Cleanup failed: \(cleanupError.localizedDescription)"
                )
            }
            throw error
        }
    }

    public func stop(grace: Duration = .seconds(3)) async throws {
        guard let process else {
            await finishOutputCapture()
            return
        }
        let clock = ContinuousClock()
        if process.isRunning {
            process.terminate()
            let deadline = clock.now.advanced(by: grace)
            while process.isRunning && clock.now < deadline {
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        if process.isRunning {
            process.interrupt()
            let interruptDeadline = clock.now.advanced(by: .seconds(1))
            while process.isRunning && clock.now < interruptDeadline {
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        if process.isRunning {
            let pid = process.processIdentifier
            guard pid > 1, kill(pid, SIGKILL) == 0 || errno == ESRCH else {
                throw ServiceError.commandFailed(executable: executableURL.path, status: -1, message: "Could not terminate dnsmasq PID \(pid).")
            }
            let killDeadline = clock.now.advanced(by: .seconds(2))
            while process.isRunning && clock.now < killDeadline {
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
        guard !process.isRunning else {
            throw ServiceError.commandFailed(executable: executableURL.path, status: -1, message: "dnsmasq did not exit after SIGKILL.")
        }
        if let ownershipLedgerURL { try OwnedProcessLedger.remove(at: ownershipLedgerURL) }
        await finishOutputCapture()
        self.process = nil
        outputPipe = nil
    }

    public func capturedOutput() -> String { recentOutput }

    private func consumeOutput(_ data: Data, ingress: BoundedDNSMasqOutputIngress) async {
        let dropped = ingress.takeDroppedChunkCount()
        if dropped > 0 {
            droppedOutputChunkCount += dropped
            observationHandler?(.gap(droppedOutputCount: dropped))
        }
        for output in outputFramer.ingest(data, streamLoss: dropped > 0) {
            await appendOutput(output)
        }
    }

    private func flushOutput(ingress: BoundedDNSMasqOutputIngress) async {
        let dropped = ingress.takeDroppedChunkCount()
        if dropped > 0 {
            droppedOutputChunkCount += dropped
            observationHandler?(.gap(droppedOutputCount: dropped))
        }
        for output in outputFramer.finish(streamLoss: dropped > 0) {
            await appendOutput(output)
        }
    }

    private func finishOutputCapture() async {
        outputPipe?.fileHandleForWriting.closeFile()
        if let outputReaderTask {
            await outputReaderTask.value
        } else {
            outputIngress?.finish()
        }
        if let outputDrainTask { await outputDrainTask.value }
        outputReaderTask = nil
        outputDrainTask = nil
        outputIngress = nil
    }

    private func appendOutput(_ text: String) async {
        if let observationHandler {
            for observation in observationParser.parseBounded(text) {
                observationHandler(observation)
            }
        }
        let redacted = PrivateBoundedLogSink.redact(text)
        recentOutput.append(redacted)
        if recentOutput.utf8.count > 256 * 1_024 {
            recentOutput = String(decoding: Data(recentOutput.utf8).suffix(128 * 1_024), as: UTF8.self)
        }
        guard let logSink else { return }
        do {
            try await logSink.append(redacted)
        } catch {
            logSinkFailureCount += 1
            recentOutput.append("[private dnsmasq log sink write failed]\n")
        }
    }

    private func validateRuntimeFiles(_ configuration: ProxyDHCPConfiguration) throws {
        let expectedOwner = configuration.runtimeFileOwnerUserIdentifier
            .map { uid_t($0) } ?? geteuid()
        var rootMetadata = stat()
        guard lstat(configuration.tftpRoot.path, &rootMetadata) == 0,
              rootMetadata.st_mode & S_IFMT == S_IFDIR,
              rootMetadata.st_uid == expectedOwner,
              rootMetadata.st_mode & mode_t(0o7777) == 0o550 else {
            throw ServiceError.invalidConfiguration(
                "The TFTP root must be an exact-owner, read-only group capability."
            )
        }
        try rejectExtendedAccessControlList(at: configuration.tftpRoot)
        for filename in [configuration.biosBootstrap, configuration.uefiBootstrap] {
            let url = configuration.tftpRoot.appendingPathComponent(filename)
            var metadata = stat()
            guard lstat(url.path, &metadata) == 0,
                  metadata.st_mode & S_IFMT == S_IFREG,
                  metadata.st_uid == expectedOwner,
                  metadata.st_gid == rootMetadata.st_gid,
                  metadata.st_nlink == 1,
                  metadata.st_mode & mode_t(0o7777) == 0o440 else {
                throw ServiceError.invalidConfiguration(
                    "The TFTP bootstrap is not a root-owned read-only regular file: \(filename)"
                )
            }
            try rejectExtendedAccessControlList(at: url)
        }
    }
}
