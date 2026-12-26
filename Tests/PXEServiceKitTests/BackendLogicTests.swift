import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Test("safe asset resolver accepts managed files and rejects traversal")
func safeAssetResolution() throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("Assets/image/kernel")
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("kernel".utf8).write(to: file)
    let resolver = try SafeAssetResolver(root: root)

    #expect(try resolver.resolve(relativePath: "Assets/image/kernel") == file)
    #expect(throws: ServiceError.self) { try resolver.resolve(relativePath: "../outside") }
    #expect(throws: ServiceError.self) { try resolver.resolve(relativePath: "Assets/.metadata") }
}

@Test("safe asset resolver rejects a symlink escape")
func symlinkEscape() throws {
    let root = try makeTemporaryDirectory()
    let outside = try makeTemporaryDirectory()
    defer {
        try? FileManager.default.removeItem(at: root)
        try? FileManager.default.removeItem(at: outside)
    }
    let secret = outside.appendingPathComponent("secret")
    try Data("secret".utf8).write(to: secret)
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("link"), withDestinationURL: outside)
    let resolver = try SafeAssetResolver(root: root)
    #expect(throws: ServiceError.self) { try resolver.resolve(relativePath: "link/secret") }
}

@Test("HTTP range parser handles standard and suffix ranges")
func rangeParsing() {
    let parser = HTTPRangeParser()
    #expect(parser.parse(nil, resourceSize: 1_000) == .none)
    #expect(parser.parse("bytes=100-199", resourceSize: 1_000) == .satisfiable(.init(start: 100, end: 199)))
    #expect(parser.parse("bytes=900-", resourceSize: 1_000) == .satisfiable(.init(start: 900, end: 999)))
    #expect(parser.parse("bytes=-50", resourceSize: 1_000) == .satisfiable(.init(start: 950, end: 999)))
    #expect(parser.parse("bytes=1000-1001", resourceSize: 1_000) == .unsatisfiable)
    #expect(parser.parse("bytes=0-1,4-5", resourceSize: 1_000) == .unsatisfiable)
}

@Test("HTTP router exposes only declared endpoints")
func HTTPRouteAllowlist() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let publication = try await BootScriptPublisher(libraryRoot: root).publish(
        catalog: ImageCatalog(),
        serverAddress: "192.0.2.1",
        httpPort: 8080
    )
    let menu = publication.generationURL.appendingPathComponent("menu.ipxe")
    let router = try HTTPAssetRouter(contentRoot: root)
    let imageID = UUID()

    #expect(try router.route(uri: "/healthz") == .health)
    #expect(try router.route(uri: "/boot/menu.ipxe") == .file(menu))
    #expect(throws: ServiceError.self) { try router.route(uri: "/catalog.json") }
    #expect(throws: ServiceError.self) { try router.route(uri: "/assets/%2e%2e/catalog.json") }
    #expect(throws: ServiceError.self) { try router.route(uri: "/assets/\(imageID)/casper%252f..%252fsecret") }
    #expect(throws: ServiceError.self) { try router.route(uri: "/assets/\(imageID)/casper%255c..%255csecret") }
    #expect(throws: ServiceError.self) { try router.route(uri: "/assets/\(imageID)/" + String(repeating: "a", count: 4090)) }
}

@Test("dnsmasq rendering stays proxy-only and prevents iPXE loops")
func DNSMasqRendering() throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let configuration = ProxyDHCPConfiguration(
        interfaceName: "en7",
        subnetNetwork: "192.168.50.0",
        subnetMask: "255.255.255.0",
        serverAddress: "192.168.50.2",
        tftpRoot: root
    )
    let rendered = try configuration.renderedDNSMasqConfiguration()
    #expect(rendered.contains("port=0"))
    #expect(rendered.contains("dhcp-range=192.168.50.0,proxy,255.255.255.0"))
    #expect(rendered.contains("dhcp-match=set:ipxe,175"))
    #expect(rendered.contains("dhcp-boot=tag:ipxe,http://192.168.50.2:8080/boot/menu.ipxe"))
    #expect(rendered.contains("pxe-service=tag:!ipxe"))
    #expect(rendered.contains("user=_pxestudio"))
    #expect(rendered.contains("group=_pxestudio"))
    #expect(!rendered.contains("tftp-secure"))
    #expect(rendered.contains("tftp-no-blocksize"))
    #expect(!rendered.contains("dhcp-authoritative"))
}

@Test("lease heartbeat extends only a matching live lease")
func leaseHeartbeat() throws {
    let start = Date(timeIntervalSince1970: 1_000)
    var machine = ServiceLeaseStateMachine(timeToLive: 30)
    let lease = machine.acquire(ownerPID: 42, now: start)
    let extended = try machine.heartbeat(leaseID: lease.id, ownerPID: 42, now: start.addingTimeInterval(10))
    #expect(extended.expiresAt == start.addingTimeInterval(40))
    #expect(machine.isExpired(at: start.addingTimeInterval(41)))
    #expect(throws: ServiceError.self) {
        try machine.heartbeat(leaseID: UUID(), ownerPID: 42, now: start)
    }
}

@Test("expired leases are rejected for heartbeat and reclaim")
func expiredLeaseTransitions() throws {
    let start = Date(timeIntervalSince1970: 1_000)
    var machine = ServiceLeaseStateMachine(timeToLive: 30)
    let lease = machine.acquire(ownerPID: 42, now: start)

    #expect(machine.isExpired(at: start.addingTimeInterval(29)) == false)
    #expect(throws: ServiceError.self) {
        try machine.heartbeat(leaseID: lease.id, ownerPID: 42, now: start.addingTimeInterval(30))
    }

    #expect(throws: ServiceError.self) {
        try machine.reclaim(leaseID: lease.id, ownerPID: 99, now: start.addingTimeInterval(30))
    }
}

@Test("lease enforcement uses monotonic elapsed time across wall-clock changes")
func monotonicLeaseEnforcement() async throws {
    let clock = TestMonotonicClock()
    let manager = ServiceLeaseManager(timeToLive: 30, monotonicNow: { clock.read() })
    let wallStart = Date(timeIntervalSince1970: 10_000)
    let lease = await manager.acquire(ownerPID: 42, now: wallStart)

    clock.advance(seconds: 10)
    _ = try await manager.heartbeat(
        leaseID: lease.id,
        ownerPID: 42,
        now: wallStart.addingTimeInterval(-3_600)
    )
    clock.advance(seconds: 29)
    #expect(!(await manager.isExpired()))
    clock.advance(seconds: 1)
    #expect(await manager.isExpired())
}

@Test("live lease can be reclaimed by a replacement process")
func leaseReclaim() async throws {
    let clock = TestMonotonicClock()
    let manager = ServiceLeaseManager(timeToLive: 30, monotonicNow: { clock.read() })
    let start = Date(timeIntervalSince1970: 10_000)
    let lease = await manager.acquire(ownerPID: 42, now: start)

    clock.advance(seconds: 10)
    let reclaimed = try await manager.reclaim(
        leaseID: lease.id,
        ownerPID: 84,
        now: start.addingTimeInterval(10)
    )
    #expect(reclaimed.id == lease.id)
    #expect(reclaimed.ownerPID == 84)
    await #expect(throws: ServiceError.self) {
        _ = try await manager.heartbeat(leaseID: lease.id, ownerPID: 42)
    }
    _ = try await manager.heartbeat(leaseID: lease.id, ownerPID: 84)
}

@Test("actor lease state clears on release")
func actorLeaseReleaseAndClear() async throws {
    let manager = ServiceLeaseManager(timeToLive: 30, monotonicNow: TestMonotonicClock().read)
    let lease = await manager.acquire(ownerPID: 99, now: Date(timeIntervalSince1970: 10_000))
    #expect(await manager.current() != nil)

    let released = await manager.release(leaseID: lease.id)
    #expect(released)
    #expect(await manager.current() == nil)

    await #expect(throws: ServiceError.self) {
        _ = try await manager.heartbeat(leaseID: lease.id, ownerPID: 99)
    }

    await manager.clear()
    #expect(await manager.current() == nil)
}

@Test("daemon interface resolution requires active wired Ethernet")
func daemonWiredInterfaceValidation() throws {
    let wifi = IPv4InterfaceCandidate(
        name: "en0",
        address: "192.168.50.10",
        netmask: "255.255.255.0",
        isUp: true,
        isRunning: true,
        isLoopback: false,
        linkKind: .wifi
    )
    let inactiveEthernet = IPv4InterfaceCandidate(
        name: "en7",
        address: "192.168.50.11",
        netmask: "255.255.255.0",
        isUp: true,
        isRunning: false,
        isLoopback: false,
        linkKind: .ethernet
    )
    let ethernet = IPv4InterfaceCandidate(
        name: "en8",
        address: "192.168.50.12",
        netmask: "255.255.255.0",
        isUp: true,
        isRunning: true,
        isLoopback: false,
        linkKind: .ethernet
    )
    let resolver = IPv4InterfaceResolver(candidates: { [wifi, inactiveEthernet, ethernet] })

    #expect(throws: ServiceError.self) {
        try resolver.resolve(interfaceName: "en0", address: "192.168.50.10")
    }
    #expect(throws: ServiceError.self) {
        try resolver.resolve(interfaceName: "en7", address: "192.168.50.11")
    }
    let binding = try resolver.resolve(interfaceName: "en8", address: "192.168.50.12")
    #expect(binding.network == "192.168.50.0")
    #expect(binding.prefixLength == 24)
}

@Test("daemon interface resolver rejects non-contiguous netmasks")
func daemonInterfaceResolutionRejectsNonContiguousNetmasks() throws {
    let wiredBadMask = IPv4InterfaceCandidate(
        name: "en9",
        address: "192.168.50.20",
        netmask: "255.255.255.1",
        isUp: true,
        isRunning: true,
        isLoopback: false,
        linkKind: .ethernet
    )
    let resolver = IPv4InterfaceResolver(candidates: { [wiredBadMask] })

    #expect(throws: ServiceError.self) {
        _ = try resolver.resolve(interfaceName: "en9", address: "192.168.50.20")
    }
}

@Test("daemon interface resolver rejects wifi interfaces")
func daemonInterfaceResolutionRejectsWifiLinkKind() throws {
    let wired = IPv4InterfaceCandidate(
        name: "en0",
        address: "192.168.50.10",
        netmask: "255.255.255.0",
        isUp: true,
        isRunning: true,
        isLoopback: false,
        linkKind: .wifi
    )
    let resolver = IPv4InterfaceResolver(candidates: { [wired] })

    #expect(throws: ServiceError.self) {
        _ = try resolver.resolve(interfaceName: "en0", address: "192.168.50.10")
    }
}

@Test("XPC admission reserves control capacity and enforces class limits")
func xpcWorkAdmissionLimits() throws {
    let controller = XPCWorkAdmissionController(limits: XPCWorkLimits(
        globalTotal: 3,
        globalGeneral: 2,
        perConnectionTotal: 3,
        perConnectionGeneral: 2,
        diagnostics: 1,
        importDescriptors: 1,
        mutations: 1
    ))
    let connection = UUID()

    let diagnostic = try #require(controller.acquire(connectionID: connection, workClass: .diagnostics))
    #expect(controller.acquire(connectionID: connection, workClass: .diagnostics) == nil)
    let mutation = try #require(controller.acquire(connectionID: connection, workClass: .mutation))
    #expect(controller.acquire(connectionID: connection, workClass: .regular) == nil)

    let control = try #require(controller.acquire(connectionID: connection, workClass: .control))
    #expect(controller.snapshot().total == 3)
    #expect(controller.snapshot().general == 2)
    #expect(controller.acquire(connectionID: UUID(), workClass: .control) == nil)

    diagnostic.release()
    diagnostic.release()
    mutation.release()
    control.release()
    #expect(controller.snapshot().total == 0)
    #expect(controller.snapshot().general == 0)
}

@Test("XPC shutdown lane remains available under saturation and is bounded")
func xpcShutdownAdmissionLane() throws {
    let controller = XPCWorkAdmissionController(limits: XPCWorkLimits(
        globalTotal: 1,
        globalGeneral: 1,
        perConnectionTotal: 1,
        perConnectionGeneral: 1,
        diagnostics: 1,
        importDescriptors: 1,
        mutations: 1,
        shutdowns: 1
    ))
    let saturatedConnection = UUID()
    let replacementConnection = UUID()
    let ordinary = try #require(controller.acquire(connectionID: saturatedConnection, workClass: .regular))

    let shutdown = try #require(controller.acquire(connectionID: replacementConnection, workClass: .shutdown))
    #expect(controller.acquire(connectionID: UUID(), workClass: .shutdown) == nil)
    #expect(controller.snapshot().total == 2)
    #expect(controller.snapshot().general == 1)

    shutdown.release()
    ordinary.release()
    #expect(controller.snapshot().total == 0)
}

@Test("last owner connection invalidation stops service even while its process is exiting")
func ownerDisconnectStopPolicyIsConnectionBound() {
    let ownerGeneration = UUID()
    let liveOwner = DaemonXPCClientIdentity(
        processIdentifier: getpid(),
        effectiveUserIdentifier: geteuid(),
        connectionGeneration: ownerGeneration
    )
    let otherProcess = DaemonXPCClientIdentity(
        processIdentifier: getpid() + 1,
        effectiveUserIdentifier: geteuid()
    )
    let replacementConnection = DaemonXPCClientIdentity(
        processIdentifier: liveOwner.processIdentifier,
        effectiveUserIdentifier: liveOwner.effectiveUserIdentifier,
        connectionGeneration: UUID()
    )

    #expect(kill(getpid(), 0) == 0)
    #expect(DaemonServiceRuntime.requiresStopAfterLastOwnerConnectionInvalidates(
        owner: liveOwner,
        disconnectedClient: liveOwner,
        serviceIsActive: true
    ))
    #expect(!DaemonServiceRuntime.requiresStopAfterLastOwnerConnectionInvalidates(
        owner: liveOwner,
        disconnectedClient: otherProcess,
        serviceIsActive: true
    ))
    #expect(!DaemonServiceRuntime.requiresStopAfterLastOwnerConnectionInvalidates(
        owner: liveOwner,
        disconnectedClient: replacementConnection,
        serviceIsActive: true
    ))
    #expect(!DaemonServiceRuntime.requiresStopAfterLastOwnerConnectionInvalidates(
        owner: liveOwner,
        disconnectedClient: liveOwner,
        serviceIsActive: false
    ))
}

@Test("command idempotency is isolated by exact XPC connection generation")
func commandIdempotencyIsConnectionGenerationBound() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let commandID = UUID()
    let generationOne = UUID()
    let generationTwo = UUID()
    let firstClient = DaemonXPCClientIdentity(
        processIdentifier: getpid(),
        effectiveUserIdentifier: geteuid(),
        connectionGeneration: generationOne
    )
    let replacementClient = DaemonXPCClientIdentity(
        processIdentifier: firstClient.processIdentifier,
        effectiveUserIdentifier: firstClient.effectiveUserIdentifier,
        connectionGeneration: generationTwo
    )
    let runtime = DaemonServiceRuntime(baseRoot: root)
    let stopRequest = DaemonXPCRequest(
        commandID: commandID,
        payload: .stopTestClient(.init())
    )
    let statusRequest = DaemonXPCRequest(
        commandID: commandID,
        payload: .testClientStatus(.init())
    )

    let first = await runtime.handle(stopRequest, client: firstClient)
    #expect(first.failure == nil)
    // A successful stop must populate this connection's command cache, while
    // the new generation below must still execute its own status request.
    let sameGenerationReuse = await runtime.handle(statusRequest, client: firstClient)
    #expect(sameGenerationReuse.failure?.code == "duplicateCommand")
    let replacement = await runtime.handle(
        statusRequest,
        client: replacementClient
    )
    #expect(replacement.failure == nil)
    #expect(replacement.kind == .testClientStatus)
    guard case .success(.testClientStatus(let status)) = replacement.result else {
        Issue.record("The replacement connection did not execute its own status command.")
        return
    }
    #expect(!status.running)
    #expect(status.evidenceRoot == nil)
}

@Test("XPC admission isolates noisy connections")
func xpcWorkAdmissionPerConnection() throws {
    let controller = XPCWorkAdmissionController(limits: XPCWorkLimits(
        globalTotal: 6,
        globalGeneral: 4,
        perConnectionTotal: 2,
        perConnectionGeneral: 1,
        diagnostics: 2,
        importDescriptors: 2,
        mutations: 2
    ))
    let noisyConnection = UUID()
    let otherConnection = UUID()

    let noisy = try #require(controller.acquire(connectionID: noisyConnection, workClass: .regular))
    #expect(controller.acquire(connectionID: noisyConnection, workClass: .mutation) == nil)
    let reserved = try #require(controller.acquire(connectionID: noisyConnection, workClass: .control))
    #expect(controller.acquire(connectionID: noisyConnection, workClass: .control) == nil)
    let other = try #require(controller.acquire(connectionID: otherConnection, workClass: .mutation))

    noisy.release()
    reserved.release()
    other.release()
    #expect(controller.snapshot().total == 0)
}

@Test("mounted ISO classifier requires known kernel assets")
func ISOClassification() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let diskInfo = root.appendingPathComponent(".disk/info")
    let kernel = root.appendingPathComponent("casper/vmlinuz")
    let initrd = root.appendingPathComponent("casper/initrd")
    try FileManager.default.createDirectory(at: diskInfo.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: kernel.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("Ubuntu 24.04.4 LTS".utf8).write(to: diskInfo)
    try Data("kernel".utf8).write(to: kernel)
    try Data("initrd".utf8).write(to: initrd)

    let classification = try await BundledISOClassifier().classify(sourceFilename: "ubuntu.iso", mountedAt: root)
    #expect(classification.family == .ubuntu)
    #expect(classification.version == "24.04.4")
    #expect(classification.requiredRelativePaths == ["casper/vmlinuz", "casper/initrd"])
    #expect(classification.recipeID == "org.pxestudio.ubuntu.lts")
    #expect(classification.kernelArguments == ["ip=dhcp", "boot=casper"])
    #expect(!classification.supportedFirmware.contains(.secureBootX64))
}

@Test("bounded ISO partition inspection distinguishes GPT, MBR, and hybrid headers")
func ISOPartitionLayoutInspection() {
    func writeUInt32(_ value: UInt32, at offset: Int, into data: inout Data) {
        for index in 0..<4 {
            data[offset + index] = UInt8((value >> UInt32(index * 8)) & 0xff)
        }
    }

    func writeUInt64(_ value: UInt64, at offset: Int, into data: inout Data) {
        for index in 0..<8 {
            data[offset + index] = UInt8((value >> UInt64(index * 8)) & 0xff)
        }
    }

    func addMBR(to data: inout Data) {
        data[510] = 0x55
        data[511] = 0xAA
        data[446 + 4] = 0x83
        writeUInt32(1, at: 446 + 8, into: &data)
        writeUInt32(32, at: 446 + 12, into: &data)
    }

    func addGPT(to data: inout Data) {
        let signature = Array("EFI PART".utf8)
        for (index, byte) in signature.enumerated() {
            data[512 + index] = byte
        }
        writeUInt32(92, at: 512 + 12, into: &data)
        writeUInt64(1, at: 512 + 24, into: &data)
    }

    let unknown = Data(repeating: 0, count: 1_024)
    #expect(ISOPartitionLayoutInspector.classify(unknown) == ISOPartitionLayout.unknown)

    var mbr = Data(repeating: 0, count: 1_024)
    addMBR(to: &mbr)
    #expect(ISOPartitionLayoutInspector.classify(mbr) == ISOPartitionLayout.mbr)

    var gpt = Data(repeating: 0, count: 1_024)
    addGPT(to: &gpt)
    #expect(ISOPartitionLayoutInspector.classify(gpt) == ISOPartitionLayout.gpt)

    var hybrid = mbr
    addGPT(to: &hybrid)
    #expect(ISOPartitionLayoutInspector.classify(hybrid) == ISOPartitionLayout.hybrid)
}

@Test("SMB manager invokes sharing directly and removes only owned names")
func SMBCommandSafety() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = root.appendingPathComponent("Windows", isDirectory: true)
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    let runner = RecordingCommandRunner()
    let manager = try TemporarySMBShareManager(
        allowedRoot: root,
        ledgerURL: root.appendingPathComponent("state/shares.json"),
        runner: runner,
        canMutateExternalShares: true
    )
    let share = try await manager.createShare(directory: source)
    #expect(share.name.hasPrefix("PXEStudio-"))
    let commands = await runner.commands
    #expect(commands.count == 2)
    #expect(commands[0].arguments.contains("-n"))
    #expect(commands[0].arguments.contains(share.name))
    #expect(commands[0].arguments.contains("-R"))
    #expect(commands[0].arguments.contains("1"))
    #expect(commands[0].arguments.contains("-g"))
    #expect(commands[0].arguments.contains("000"))
    #expect(commands[0].arguments.contains("-E"))
    let ledger = root.appendingPathComponent("state/shares.json")
    let permissions = try FileManager.default.attributesOfItem(atPath: ledger.path)[.posixPermissions] as? NSNumber
    #expect(permissions?.intValue == 0o600)
    await #expect(throws: ServiceError.self) { try await manager.removeShare(named: "PersonalShare") }
    try await manager.removeShare(named: share.name)
    #expect(await manager.activeShares().isEmpty)
}

@Test("SMB orphan cleanup reclaims every ledgered share on startup")
func smbOrphanCleanupReclaimsLedgeredShares() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let source = root.appendingPathComponent("Windows", isDirectory: true)
    try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
    let ledgerShare = TemporarySMBShare(
        name: "PXEStudio-" + String(repeating: "a", count: 32),
        directory: source
    )
    let ledgerURL = root.appendingPathComponent("state/shares.json")
    try FileManager.default.createDirectory(
        at: ledgerURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    let ledgerData = try JSONEncoder().encode([ledgerShare])
    try ledgerData.write(to: ledgerURL)

    let runner = RecordingCommandRunner(seedRecords: [
        ledgerShare.name: (ledgerShare.directory.path, ledgerShare.name),
    ])
    let manager = try TemporarySMBShareManager(
        allowedRoot: root,
        ledgerURL: ledgerURL,
        runner: runner,
        canMutateExternalShares: true
    )

    try await manager.cleanUpOrphans()
    #expect(await manager.activeShares().isEmpty)
    let commands = await runner.commands
    #expect(commands.contains(where: { $0.arguments == ["-l", "-f", "json"] }))
    #expect(commands.contains(where: { $0.arguments == ["-r", ledgerShare.name] }))
}

@Test("SMB orphan cleanup rejects invalid share names in persisted ledgers")
func smbOrphanCleanupRejectsMalformedLedgerNames() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let badShare = TemporarySMBShare(
        name: "PXEStudio-not-a-valid-hex-name",
        directory: root.appendingPathComponent("Windows", isDirectory: true)
    )
    let ledgerURL = root.appendingPathComponent("state/shares.json")
    try FileManager.default.createDirectory(
        at: ledgerURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try JSONEncoder().encode([badShare]).write(to: ledgerURL)

    let runner = RecordingCommandRunner()
    let manager = try TemporarySMBShareManager(
        allowedRoot: root,
        ledgerURL: ledgerURL,
        runner: runner
    )

    await #expect(throws: ServiceError.self) {
        try await manager.cleanUpOrphans()
    }
    #expect(await runner.commands.isEmpty)
}

@Test("SMB orphan cleanup rejects out-of-scope share paths in persisted ledgers")
func smbOrphanCleanupRejectsOutOfScopeLedgerPaths() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let outOfScopeShare = TemporarySMBShare(
        name: "PXEStudio-" + String(repeating: "b", count: 32),
        directory: URL(fileURLWithPath: "/private/etc")
    )
    let ledgerURL = root.appendingPathComponent("state/shares.json")
    try FileManager.default.createDirectory(
        at: ledgerURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try JSONEncoder().encode([outOfScopeShare]).write(to: ledgerURL)

    let runner = RecordingCommandRunner(seedRecords: [
        outOfScopeShare.name: (outOfScopeShare.directory.path, outOfScopeShare.name),
    ])
    let manager = try TemporarySMBShareManager(
        allowedRoot: root,
        ledgerURL: ledgerURL,
        runner: runner
    )

    await #expect(throws: ServiceError.self) {
        try await manager.cleanUpOrphans()
    }
    #expect(await runner.commands.isEmpty)
}

@Test("SMB orphan cleanup is atomic on mixed valid and invalid ledgers")
func smbOrphanCleanupIsAtomicForMixedLedgerEntries() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }

    let validShare = TemporarySMBShare(
        name: "PXEStudio-" + String(repeating: "c", count: 32),
        directory: root.appendingPathComponent("Library")
    )
    let invalidShare = TemporarySMBShare(
        name: "pxestudio-invalid",
        directory: root.appendingPathComponent("Library")
    )
    let ledgerURL = root.appendingPathComponent("state/shares.json")
    try FileManager.default.createDirectory(
        at: ledgerURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    let mixedLedger = try JSONEncoder().encode([validShare, invalidShare])
    try mixedLedger.write(to: ledgerURL)

    let runner = RecordingCommandRunner(seedRecords: [
        validShare.name: (validShare.directory.path, validShare.name)
    ])
    let manager = try TemporarySMBShareManager(
        allowedRoot: root,
        ledgerURL: ledgerURL,
        runner: runner
    )

    await #expect(throws: ServiceError.self) {
        try await manager.cleanUpOrphans()
    }
    #expect(await manager.activeShares().isEmpty)
    #expect(await runner.commands.isEmpty)
}

@Test("unvalidated Linux releases never become publishable recipes")
func unvalidatedReleaseGate() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let diskInfo = root.appendingPathComponent(".disk/info")
    let kernel = root.appendingPathComponent("casper/vmlinuz")
    let initrd = root.appendingPathComponent("casper/initrd")
    try FileManager.default.createDirectory(at: diskInfo.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: kernel.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("Ubuntu 25.10".utf8).write(to: diskInfo)
    try Data("kernel".utf8).write(to: kernel)
    try Data("initrd".utf8).write(to: initrd)

    let classification = try await BundledISOClassifier().classify(sourceFilename: "ubuntu-25.10.iso", mountedAt: root)
    #expect(classification.recipeID == nil)
    #expect(classification.recommendation?.contains("outside the validated range") == true)
}

@Test("Fedora remains action-required until an extracted Anaconda tree exists")
func FedoraTreeGate() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let treeInfo = root.appendingPathComponent(".treeinfo")
    let kernel = root.appendingPathComponent("images/pxeboot/vmlinuz")
    let initrd = root.appendingPathComponent("images/pxeboot/initrd.img")
    try FileManager.default.createDirectory(at: kernel.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("[general]\nfamily = Fedora\nversion = 44\n".utf8).write(to: treeInfo)
    try Data("kernel".utf8).write(to: kernel)
    try Data("initrd".utf8).write(to: initrd)

    let classification = try await BundledISOClassifier().classify(
        sourceFilename: "Fedora-Server-dvd-x86_64-44.iso",
        mountedAt: root
    )
    #expect(classification.recipeID == "org.pxestudio.fedora")
    #expect(classification.recommendation?.contains("extracted install tree") == true)
}

@Test("backend-ready Ubuntu remains absent until Q0/Q1 evidence is retained")
func unqualifiedUbuntuIsNotPublished() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageID = UUID()
    let iso = root.appendingPathComponent("Images/\(imageID.uuidString).iso")
    let kernel = root.appendingPathComponent("Assets/\(imageID.uuidString)/casper/vmlinuz")
    let initrd = root.appendingPathComponent("Assets/\(imageID.uuidString)/casper/initrd")
    try FileManager.default.createDirectory(at: iso.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: kernel.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("iso".utf8).write(to: iso)
    try Data("kernel".utf8).write(to: kernel)
    try Data("initrd".utf8).write(to: initrd)
    let image = ManagedBootImage(
        id: imageID,
        originalFilename: "ubuntu-24.04.4.iso",
        storedFilename: "\(imageID.uuidString).iso",
        byteCount: 3,
        sha256: testSHA256(Data("iso".utf8)),
        importedAt: Date(),
        classification: ISOClassification(
            family: .ubuntu,
            displayName: "Ubuntu",
            version: "24.04.4",
            architecture: .x86_64,
            supportedFirmware: [.bios, .uefiX64],
            requiredRelativePaths: ["casper/vmlinuz", "casper/initrd"],
            recipeID: "org.pxestudio.ubuntu.lts",
            kernelArguments: ["ip=dhcp", "boot=casper"]
        ),
        state: .ready,
        sourceIntegrityState: .verified,
        sourceIntegrity: SourceIntegrityRecord(byteCount: 3, sha256: testSHA256(Data("iso".utf8))),
        extractedAssetIntegrityState: .verified,
        extractedAssetIntegrity: [
            ExtractedAssetIntegrityRecord(
                relativePath: "casper/vmlinuz",
                byteCount: 6,
                sha256: testSHA256(Data("kernel".utf8))
            ),
            ExtractedAssetIntegrityRecord(
                relativePath: "casper/initrd",
                byteCount: 6,
                sha256: testSHA256(Data("initrd".utf8))
            ),
        ]
    )
    let publication = try await BootScriptPublisher(libraryRoot: root).publish(
        catalog: ImageCatalog(images: [image]),
        serverAddress: "192.168.50.2",
        httpPort: 8080
    )

    let manifest = try JSONDecoder().decode(
        BootGenerationManifest.self,
        from: Data(contentsOf: publication.generationURL.appendingPathComponent("manifest.json"))
    )
    #expect(manifest.imageIDs.isEmpty)
    #expect(manifest.profileIDs == nil)
    let router = try HTTPAssetRouter(contentRoot: root)
    #expect(throws: ServiceError.self) {
        try router.route(uri: "/boot/image/\(imageID.uuidString).ipxe")
    }
    #expect(throws: ServiceError.self) {
        try router.route(uri: "/assets/\(imageID.uuidString)/source.iso")
    }
}

@Test("bootstrap staging is idempotent over sealed destinations")
func bootstrapStagingIsIdempotent() async throws {
    let thirdParty = bundledThirdPartyTestFixture()
    let locator = try BundledComponentLocator(thirdPartyRoot: thirdParty)
    let tftp = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: tftp) }
    try await locator.stageBootstraps(in: tftp)
    // Seal like the runtime does, then stage again: the second staging must
    // succeed without rewriting anything (the rename-over-sealed failure the
    // app sandbox hit on live Start).
    for url in try FileManager.default.contentsOfDirectory(at: tftp, includingPropertiesForKeys: nil) {
        try FileManager.default.setAttributes([.posixPermissions: 0o440], ofItemAtPath: url.path)
    }
    let before = try FileManager.default.contentsOfDirectory(at: tftp, includingPropertiesForKeys: nil)
        .map { ($0.lastPathComponent, try Data(contentsOf: $0)) }
    try await locator.stageBootstraps(in: tftp)
    for (name, data) in before {
        #expect(try Data(contentsOf: tftp.appendingPathComponent(name)) == data)
    }
}

@Test("bundled Secure Boot shim stages only its signed sibling as ipxe.efi")
func secureBootStagingNames() async throws {
    let thirdParty = bundledThirdPartyTestFixture()
    let locator = try BundledComponentLocator(thirdPartyRoot: thirdParty)
    let components = try await locator.locateAndValidate()
    let tftp = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: tftp) }
    try await locator.stageBootstraps(in: tftp)

    #expect(components.secureBootProvenance == .bundledIPXE200)
    #expect(!components.secureBootProvenance.isActivationEligible)
    #expect(components.secureBootProvenance.firmwareTrustAnchor == "Microsoft Corporation UEFI CA 2011")
    #expect(components.secureBootProvenance.networkBootstrapFilename == "shimx64.efi")
    #expect(components.secureBootProvenance.fallbackChildFilename == "ipxe.efi")
    #expect(try Data(contentsOf: tftp.appendingPathComponent("shimx64.efi")) == Data(contentsOf: components.secureBootShim))
    #expect(try Data(contentsOf: tftp.appendingPathComponent("ipxe.efi")) == Data(contentsOf: components.secureBootSNP))
    #expect(try Data(contentsOf: tftp.appendingPathComponent("ipxe-unsigned.efi")) == Data(contentsOf: components.uefiFull))
    #expect(try Data(contentsOf: tftp.appendingPathComponent("ipxe.efi")) != Data(contentsOf: components.uefiFull))
}

@Test("runner bootstrap validates dnsmasq without requiring unrelated payloads")
func dnsmasqOnlyRunnerBootstrap() async throws {
    let source = bundledThirdPartyTestFixture()
    let fixture = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: fixture) }
    let manifest = try JSONDecoder().decode(
        ThirdPartyManifest.self,
        from: Data(contentsOf: source.appendingPathComponent("manifest.json"))
    )
    try FileManager.default.copyItem(
        at: source.appendingPathComponent("manifest.json"),
        to: fixture.appendingPathComponent("manifest.json")
    )
    let relativeDNSMasq = manifest.components.dnsmasq.binaryPath
    let destination = fixture.appendingPathComponent(relativeDNSMasq)
    try FileManager.default.createDirectory(
        at: destination.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try FileManager.default.copyItem(
        at: source.appendingPathComponent(relativeDNSMasq),
        to: destination
    )

    let stateRoot = fixture.appendingPathComponent("Runner", isDirectory: true)
    try FileManager.default.createDirectory(at: stateRoot, withIntermediateDirectories: false)
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o700],
        ofItemAtPath: stateRoot.path
    )
    let locator = BundledComponentLocator(
        thirdPartyRoot: fixture,
        runnerBootstrapTrust: .testOnly(
            resourceSealVerifier: .testOnly { _ in },
            stateRoot: stateRoot
        )
    )
    let resolved = try await locator.installValidatedDNSMasq(in: stateRoot)
    #expect(resolved != destination.standardizedFileURL)
    #expect(try Data(contentsOf: resolved) == Data(contentsOf: destination))
    await #expect(throws: (any Error).self) {
        _ = try await locator.locateAndValidate()
    }
}

@Test("Secure Boot provenance cannot be promoted by editing the bundled manifest")
func secureBootProvenanceFailsClosed() async throws {
    let sourceManifestURL = bundledThirdPartyTestFixture().appendingPathComponent("manifest.json")
    let fixture = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: fixture) }
    let manifestURL = fixture.appendingPathComponent("manifest.json")
    var manifest = try JSONDecoder().decode(
        ThirdPartyManifest.self,
        from: Data(contentsOf: sourceManifestURL)
    )
    manifest.components.secureBoot.activationState = .qualified
    try JSONEncoder().encode(manifest).write(to: manifestURL)

    let locator = try BundledComponentLocator(thirdPartyRoot: fixture)
    await #expect(throws: ServiceError.self) {
        _ = try await locator.locateAndValidate()
    }
}

private final class BundledComponentTestBundleAnchor: NSObject {}

private func bundledThirdPartyTestFixture() -> URL {
#if SWIFT_PACKAGE
    URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Resources/App/ThirdParty", isDirectory: true)
#else
    Bundle(for: BundledComponentTestBundleAnchor.self)
        .resourceURL!
        .appendingPathComponent("SourceFixtures/Resources/App/ThirdParty", isDirectory: true)
#endif
}

@Test("router DHCP diagnostic requires cached server_identifier evidence")
func routerDHCPDiagnostic() async {
    let responding = StaticCommandRunner(result: CommandResult(
        status: 0,
        standardOutput: Data("server_identifier (ip): 192.168.50.1\n".utf8),
        standardError: Data()
    ))
    let engine = DiagnosticEngine(runner: responding, ipconfigURL: URL(fileURLWithPath: "/usr/bin/true"))
    let report = await engine.routerDHCPReport(selectedInterface: "en7")
    #expect(report.severity == .information)

    let silent = StaticCommandRunner(result: CommandResult(status: 0, standardOutput: Data(), standardError: Data()))
    let silentEngine = DiagnosticEngine(runner: silent, ipconfigURL: URL(fileURLWithPath: "/usr/bin/true"))
    let warning = await silentEngine.routerDHCPReport(selectedInterface: "en7")
    #expect(warning.severity == .warning)
}

@Test("diagnostics treats PXEase-owned listeners as healthy while online")
func diagnosticsTreatsOwnedPortsAsHealthy() async {
    let engine = DiagnosticEngine(
        runner: StaticCommandRunner(result: CommandResult(
            status: 0,
            standardOutput: Data("ok".utf8),
            standardError: Data()
        )),
        ipconfigURL: URL(fileURLWithPath: "/usr/bin/true")
    )
    let reports = await engine.run(DiagnosticConfiguration(
        selectedInterface: nil,
        ownedPorts: Set([.udp(67), .tcp(8_080)]),
        dnsmasqExecutable: URL(fileURLWithPath: "/usr/bin/true")
    ))

    let udp = reports.first { $0.id == "port-udp-67" }
    let tcp = reports.first { $0.id == "port-tcp-8080" }
    #expect(udp?.severity == .information)
    #expect(udp?.detail == "IPXease owns this port for the running service.")
    #expect(tcp?.severity == .information)
    #expect(tcp?.detail == "IPXease owns this port for the running service.")
}

@Test("daemon snapshot and rejected start are read-only and idempotent")
func daemonReadOnlyDispatch() async throws {
    let parent = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: parent) }
    let base = parent.appendingPathComponent("not-created", isDirectory: true)
    let runtime = DaemonServiceRuntime(baseRoot: base)
    await runtime.disableSensitiveReadAuthorizationForTesting()
    let client = DaemonXPCClientIdentity(processIdentifier: 4242, effectiveUserIdentifier: 501)
    let snapshotRequest = DaemonXPCRequest(payload: .snapshot(.init()))
    let first = await runtime.handle(snapshotRequest, client: client)
    let second = await runtime.handle(snapshotRequest, client: client)
    #expect(first == second)
    #expect(first.failure == nil)
    guard case .snapshot(let snapshot) = try first.successPayload(for: snapshotRequest) else {
        Issue.record("Expected a typed snapshot response")
        return
    }
    #expect(snapshot.state == .stopped)
    #expect(!FileManager.default.fileExists(atPath: base.path))

    let invalidStart = DaemonXPCRequest(
        payload: .start(DaemonStartPayload(
            interfaceName: "en7",
            address: "192.168.50.2",
            proxyModeOnly: false
        ))
    )
    let rejected = await runtime.handle(invalidStart, client: client)
    #expect(rejected.failure?.message.contains("proxy mode is mandatory") == true)
    #expect(!FileManager.default.fileExists(atPath: base.path))

    let invalidHeartbeat = DaemonXPCRequest(
        payload: .heartbeat(.init(processIdentifier: 0))
    )
    let rejectedHeartbeat = await runtime.handle(invalidHeartbeat, client: client)
    #expect(rejectedHeartbeat.failure?.message.contains("process identifier is invalid") == true)
    #expect(!FileManager.default.fileExists(atPath: base.path))
}

@Test("daemon retains the full 20 GiB Ubuntu identity while the client-only launcher is unavailable")
func daemonTestClientMemoryIdentity() {
    #expect(DaemonServiceRuntime.fullUbuntuTestClientMemoryMiB == 20_480)
    #expect(!DaemonServiceRuntime.clientOnlyTestLauncherAvailable)
    #expect(DaemonServiceRuntime.clientOnlyTestLauncherUnavailableReason.contains("client-only QEMU launcher"))
    #expect(DaemonServiceRuntime.clientOnlyTestLauncherUnavailableReason.contains("Qualification Capture is a separate workflow"))
}

@Test("daemon Test Boot source cannot route through the qualification orchestrator")
func daemonTestClientDoesNotUseQualificationLauncher() throws {
    let repositoryRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    let source = try String(
        contentsOf: repositoryRoot.appendingPathComponent(
            "Sources/PXEServiceKit/DaemonServiceRuntime.swift"
        ),
        encoding: .utf8
    )
    let sectionStart = try #require(source.range(of: "// MARK: - App-driven test client"))
    let sectionEnd = try #require(source.range(
        of: "private func serviceEventPage",
        range: sectionStart.upperBound..<source.endIndex
    ))
    let section = String(source[sectionStart.lowerBound..<sectionEnd.lowerBound])

    for forbidden in [
        "run-q0-product-transaction.sh",
        "-PXEaseQualificationCapture",
        "--capture-image",
        "/Applications/PXE Studio.app",
        "testClientLauncherPath",
        "Process()",
        "process.run()",
    ] {
        #expect(!section.contains(forbidden), "Test Boot contains forbidden qualification launcher token: \(forbidden)")
    }
}

@Test("daemon Test Boot rejects an offline data plane")
func daemonTestClientRejectsOfflineAuthority() throws {
    let fixture = try daemonTestClientAuthorityFixture()
    let offline = DaemonServiceRuntime.TestClientLaunchAuthority(
        serviceInstanceID: fixture.authority.serviceInstanceID,
        configuration: nil,
        owner: nil,
        runtimeLease: nil,
        backend: nil,
        deploymentRun: nil,
        activePublication: nil
    )

    #expect(throws: ServiceError.serviceNotRunning) {
        try DaemonServiceRuntime.validateTestClientLaunchAuthority(
            offline,
            payload: fixture.payload,
            client: fixture.client,
            now: fixture.now
        )
    }
}

@Test(
    "daemon Test Boot rejects an unknown or mismatched Active generation",
    arguments: [Optional<Bool>.none, .some(false)]
)
func daemonTestClientRejectsUnprovedActive(desiredMatchesActive: Bool?) throws {
    let fixture = try daemonTestClientAuthorityFixture(
        desiredMatchesActive: desiredMatchesActive
    )

    #expect(throws: ServiceError.self) {
        try DaemonServiceRuntime.validateTestClientLaunchAuthority(
            fixture.authority,
            payload: fixture.payload,
            client: fixture.client,
            now: fixture.now
        )
    }
}

@Test("daemon Test Boot rejects unsupported firmware")
func daemonTestClientRejectsUnsupportedFirmware() throws {
    let fixture = try daemonTestClientAuthorityFixture(
        allowedFirmware: [.legacyBIOS]
    )

    #expect(throws: ServiceError.self) {
        try DaemonServiceRuntime.validateTestClientLaunchAuthority(
            fixture.authority,
            payload: fixture.payload,
            client: fixture.client,
            now: fixture.now
        )
    }
}

@Test("daemon Test Boot accepts only a complete current launch authority")
func daemonTestClientAcceptsCompleteAuthority() throws {
    let fixture = try daemonTestClientAuthorityFixture()

    let configuration = try DaemonServiceRuntime.validateTestClientLaunchAuthority(
        fixture.authority,
        payload: fixture.payload,
        client: fixture.client,
        now: fixture.now
    )
    #expect(configuration.interfaceName == "en7")
    #expect(configuration.serverAddress.rawValue == "192.0.2.10")
    #expect(configuration.httpPort == 9_090)
}

private struct DaemonTestClientAuthorityFixture {
    let authority: DaemonServiceRuntime.TestClientLaunchAuthority
    let payload: DaemonTestClientLaunchPayload
    let client: DaemonXPCClientIdentity
    let now: Date
}

private func daemonTestClientAuthorityFixture(
    desiredMatchesActive: Bool? = true,
    allowedFirmware: [PXECore.FirmwareMode] = [.legacyBIOS, .uefiX64]
) throws -> DaemonTestClientAuthorityFixture {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let client = DaemonXPCClientIdentity(
        processIdentifier: 4_242,
        effectiveUserIdentifier: 501
    )
    let serviceInstanceID = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    let generationID = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
    let lease = PXEServiceKit.ServiceLease(
        id: UUID(uuidString: "33333333-3333-4333-8333-333333333333")!,
        ownerPID: client.processIdentifier,
        expiresAt: now.addingTimeInterval(60)
    )
    let configuration = try PXECore.ServerConfiguration(
        interfaceName: "en7",
        subnet: PXECore.IPv4Subnet(cidr: "192.0.2.0/24"),
        serverAddress: PXECore.IPv4Address("192.0.2.10"),
        httpPort: 9_090,
        libraryRootPath: "/tmp/PXE/Library",
        tftpRootPath: "/tmp/PXE/TFTP",
        secureBootEnabled: false
    )
    let publication = PXECore.BootMenuPublicationSnapshot(
        state: .active,
        generationID: generationID,
        catalogRevision: 7,
        entries: [
            PXECore.BootMenuPublicationEntry(
                id: "verified-test-media",
                imageID: UUID(uuidString: "44444444-4444-4444-8444-444444444444"),
                title: "Verified test media",
                allowedFirmware: allowedFirmware,
                scriptPath: "menu/verified-test-media.ipxe"
            ),
        ],
        defaultEntryID: "verified-test-media",
        timeoutMilliseconds: 5_000,
        desiredMatchesActive: desiredMatchesActive,
        observedAt: now
    )
    let backend = BackendServiceSnapshot(
        state: .running,
        lease: lease,
        startedAt: now.addingTimeInterval(-30),
        activeGeneration: generationID.uuidString.lowercased()
    )
    let deploymentRun = PXECore.DeploymentRunIdentity(
        serviceInstanceID: serviceInstanceID,
        publicationGenerationID: generationID,
        catalogRevision: 7
    )
    let authority = DaemonServiceRuntime.TestClientLaunchAuthority(
        serviceInstanceID: serviceInstanceID,
        configuration: configuration,
        owner: client,
        runtimeLease: lease,
        backend: backend,
        deploymentRun: deploymentRun,
        activePublication: publication
    )
    let payload = DaemonTestClientLaunchPayload(
        interfaceName: "en7",
        firmware: .uefiX64,
        captureImageID: nil,
        diskMegabytes: 65_536,
        displayCocoa: false,
        timeoutSeconds: 14_400
    )
    return DaemonTestClientAuthorityFixture(
        authority: authority,
        payload: payload,
        client: client,
        now: now
    )
}

@Test("idle daemon snapshots reconcile an existing catalog without listeners")
func daemonIdleCatalogReconciliation() async throws {
    let base = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: base) }
    let libraryRoot = base.appendingPathComponent("Library", isDirectory: true)
    let imageID = UUID()
    let image = ManagedBootImage(
        id: imageID,
        originalFilename: "unsupported.iso",
        storedFilename: "\(imageID.uuidString).iso",
        byteCount: 1,
        sha256: String(repeating: "1", count: 64),
        importedAt: Date(),
        classification: .unknown,
        state: .unsupported,
        statusMessage: "No recipe"
    )
    try await CatalogStore(catalogURL: libraryRoot.appendingPathComponent("catalog.sqlite3"))
        .save(ImageCatalog(revision: 7, images: [image]))

    let runtime = DaemonServiceRuntime(baseRoot: base)
    await runtime.disableSensitiveReadAuthorizationForTesting()
    let request = DaemonXPCRequest(payload: .snapshot(.init()))
    let client = DaemonXPCClientIdentity(processIdentifier: 77, effectiveUserIdentifier: 501)
    let response = await runtime.handle(request, client: client)
    guard case .snapshot(let snapshot) = try response.successPayload(for: request) else {
        Issue.record("Expected a typed snapshot response")
        return
    }
    #expect(snapshot.state == .stopped)
    #expect(snapshot.images.map(\.id) == [imageID])
}

@Test("command IDs are scoped, fingerprinted, and return the cached result")
func commandFingerprinting() async {
    let runtime = DaemonServiceRuntime(baseRoot: URL(fileURLWithPath: "/nonexistent/pxe-test"))
    let client = DaemonXPCClientIdentity(processIdentifier: 88, effectiveUserIdentifier: 501)
    let commandID = UUID()
    let snapshot = DaemonXPCRequest(commandID: commandID, payload: .snapshot(.init()))
    let first = await runtime.handle(snapshot, client: client)
    let duplicate = await runtime.handle(snapshot, client: client)
    #expect(first == duplicate)

    let reused = DaemonXPCRequest(
        commandID: commandID,
        payload: .heartbeat(.init(processIdentifier: 999))
    )
    let rejected = await runtime.handle(reused, client: client)
    #expect(rejected.failure?.message.contains("already used") == true)
}

@Test("orphaned ISO cleanup detaches only the exact ledgered image association")
func diskImageMountCrashCleanup() async throws {
    let fixture = try makeDiskImageLedgerFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let ledger = try DiskImageMountLedger(
        ledgerURL: fixture.ledgerURL,
        allowedImagesRoot: fixture.images
    )
    try ledger.recordProvisional(imageURL: fixture.image)
    try ledger.recordAttached(
        imageURL: fixture.image,
        mounted: MountedDiskImage(deviceIdentifier: "/dev/disk99", mountPoint: URL(fileURLWithPath: "/Volumes/PXE-Test"))
    )
    let permissions = try FileManager.default.attributesOfItem(atPath: fixture.ledgerURL.path)[.posixPermissions] as? NSNumber
    #expect(permissions?.intValue == 0o600)
    let runner = DiskImageStateRunner(imagePath: fixture.image.path, device: "/dev/disk99")
    try await ledger.cleanOrphan(runner: runner, executableURL: URL(fileURLWithPath: "/usr/bin/true"))
    #expect(!FileManager.default.fileExists(atPath: fixture.ledgerURL.path))
    #expect(await runner.ejectTargets == ["/dev/disk99"])
}

@Test("orphaned manual ISO cleanup unmounts before detaching the exact whole device")
func diskImageManualMountCrashCleanupOrder() async throws {
    let fixture = try makeDiskImageLedgerFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let mountState = SyntheticMountState(isMounted: true)
    let ledger = try DiskImageMountLedger(
        ledgerURL: fixture.ledgerURL,
        allowedImagesRoot: fixture.images,
        ownerUserID: geteuid(),
        mountedFileSystemInspector: { _, wholeDevice in
            wholeDevice == "/dev/disk99" && mountState.isMounted
        }
    )
    try ledger.recordProvisional(imageURL: fixture.image)
    try ledger.recordAttached(
        imageURL: fixture.image,
        mounted: MountedDiskImage(
            deviceIdentifier: "/dev/disk99",
            mountPoint: URL(fileURLWithPath: "/private/tmp/PXE-Manual-Mount")
        )
    )
    let runner = DiskImageStateRunner(
        imagePath: fixture.image.path,
        device: "/dev/disk99",
        mountState: mountState
    )

    try await ledger.cleanOrphan(
        runner: runner,
        executableURL: URL(fileURLWithPath: "/usr/bin/hdiutil"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount")
    )

    #expect(await runner.cleanupSequence == ["umount", "eject"])
    #expect(!mountState.isMounted)
    #expect(!FileManager.default.fileExists(atPath: fixture.ledgerURL.path))
}

@Test("ISO mount ledger rejects a mounted token for another managed source")
func diskImageMountLedgerRejectsMismatchedMountedSource() throws {
    let fixture = try makeDiskImageLedgerFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let otherImage = fixture.images.appendingPathComponent("other.iso")
    try Data("other".utf8).write(to: otherImage)
    let ledger = try DiskImageMountLedger(
        ledgerURL: fixture.ledgerURL,
        allowedImagesRoot: fixture.images
    )
    try ledger.recordProvisional(imageURL: fixture.image)

    #expect(throws: ServiceError.self) {
        try ledger.recordAttached(
            imageURL: fixture.image,
            mounted: MountedDiskImage(
                deviceIdentifier: "/dev/disk99",
                mountPoint: URL(fileURLWithPath: "/private/tmp/PXE-Mismatched-Mount"),
                sourceImageURL: otherImage
            )
        )
    }
    let record = try JSONDecoder().decode(
        DiskImageMountRecord.self,
        from: Data(contentsOf: fixture.ledgerURL)
    )
    #expect(record.deviceIdentifier == nil)
}

@Test("ISO mount ledger creates, atomically updates, and reopens private state")
func diskImageMountLedgerPersistence() async throws {
    let fixture = try makeDiskImageLedgerFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let ledger = try DiskImageMountLedger(
        ledgerURL: fixture.ledgerURL,
        allowedImagesRoot: fixture.images
    )

    try ledger.recordProvisional(imageURL: fixture.image)
    let provisionalAttributes = try FileManager.default.attributesOfItem(atPath: fixture.ledgerURL.path)
    let provisionalRecord = try JSONDecoder().decode(
        DiskImageMountRecord.self,
        from: Data(contentsOf: fixture.ledgerURL)
    )
    #expect((provisionalAttributes[.ownerAccountID] as? NSNumber)?.uint32Value == geteuid())
    #expect((provisionalAttributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    #expect(provisionalAttributes[.protectionKey] as? FileProtectionType != .completeUnlessOpen)
    #expect(provisionalRecord.imagePath == fixture.image.path)
    #expect(provisionalRecord.deviceIdentifier == nil)

    try ledger.recordAttached(
        imageURL: fixture.image,
        mounted: MountedDiskImage(
            deviceIdentifier: "/dev/disk99",
            mountPoint: URL(fileURLWithPath: "/Volumes/PXE-Test")
        )
    )
    let attachedAttributes = try FileManager.default.attributesOfItem(atPath: fixture.ledgerURL.path)
    let attachedRecord = try JSONDecoder().decode(
        DiskImageMountRecord.self,
        from: Data(contentsOf: fixture.ledgerURL)
    )
    #expect(attachedAttributes[.systemFileNumber] as? NSNumber != provisionalAttributes[.systemFileNumber] as? NSNumber)
    #expect((attachedAttributes[.ownerAccountID] as? NSNumber)?.uint32Value == geteuid())
    #expect((attachedAttributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    #expect(attachedAttributes[.protectionKey] as? FileProtectionType != .completeUnlessOpen)
    #expect(attachedRecord.deviceIdentifier == "/dev/disk99")
    #expect(try FileManager.default.contentsOfDirectory(
        atPath: fixture.ledgerURL.deletingLastPathComponent().path
    ) == [fixture.ledgerURL.lastPathComponent])

    let reopened = try DiskImageMountLedger(
        ledgerURL: fixture.ledgerURL,
        allowedImagesRoot: fixture.images
    )
    let runner = DiskImageStateRunner(imagePath: fixture.image.path, device: "/dev/disk99")
    try await reopened.cleanOrphan(runner: runner, executableURL: URL(fileURLWithPath: "/usr/bin/true"))
    #expect(await runner.ejectTargets == ["/dev/disk99"])
    #expect(!FileManager.default.fileExists(atPath: fixture.ledgerURL.path))
}

@Test("provisional ISO mount ledger recovers an attachment after a crash")
func provisionalDiskImageMountCrashCleanup() async throws {
    let fixture = try makeDiskImageLedgerFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let ledger = try DiskImageMountLedger(
        ledgerURL: fixture.ledgerURL,
        allowedImagesRoot: fixture.images
    )
    try ledger.recordProvisional(imageURL: fixture.image)

    let runner = DiskImageStateRunner(imagePath: fixture.image.path, device: "/dev/disk98")
    try await ledger.cleanOrphan(runner: runner, executableURL: URL(fileURLWithPath: "/usr/bin/true"))
    #expect(await runner.ejectTargets == ["/dev/disk98"])
    #expect(!FileManager.default.fileExists(atPath: fixture.ledgerURL.path))
}

@Test("a completed attach attempt skips startup-only provisional polling")
func completedDiskImageAttachAttemptDoesNotPoll() async throws {
    let fixture = try makeDiskImageLedgerFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let ledger = try DiskImageMountLedger(
        ledgerURL: fixture.ledgerURL,
        allowedImagesRoot: fixture.images
    )
    try ledger.recordProvisional(imageURL: fixture.image)
    let runner = DiskImageStateRunner(imagePath: fixture.image.path, devices: [])

    try await ledger.cleanOrphan(
        runner: runner,
        executableURL: URL(fileURLWithPath: "/usr/bin/true"),
        awaitProvisionalAttachment: false
    )

    #expect(await runner.infoQueryCount == 1)
    #expect(!FileManager.default.fileExists(atPath: fixture.ledgerURL.path))
}

@Test("legacy slice ledger resolves and detaches its exact whole image device")
func legacySliceDiskImageMountCrashCleanup() async throws {
    let fixture = try makeDiskImageLedgerFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    try FileManager.default.createDirectory(
        at: fixture.ledgerURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try JSONEncoder().encode(DiskImageMountRecord(
        imagePath: fixture.image.path,
        deviceIdentifier: "/dev/disk96s1",
        mountPoint: "/Volumes/PXE-Legacy",
        createdAt: Date()
    )).write(to: fixture.ledgerURL)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fixture.ledgerURL.path)

    let ledger = try DiskImageMountLedger(
        ledgerURL: fixture.ledgerURL,
        allowedImagesRoot: fixture.images
    )
    let runner = DiskImageStateRunner(imagePath: fixture.image.path, device: "/dev/disk96")
    try await ledger.cleanOrphan(runner: runner, executableURL: URL(fileURLWithPath: "/usr/bin/true"))
    #expect(await runner.ejectTargets == ["/dev/disk96"])
    #expect(!FileManager.default.fileExists(atPath: fixture.ledgerURL.path))
}

@Test("provisional ISO cleanup fails closed for duplicate exact-image attachments")
func duplicateDiskImageMountCrashCleanupFailsClosed() async throws {
    let fixture = try makeDiskImageLedgerFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let ledger = try DiskImageMountLedger(
        ledgerURL: fixture.ledgerURL,
        allowedImagesRoot: fixture.images
    )
    try ledger.recordProvisional(imageURL: fixture.image)
    let runner = DiskImageStateRunner(
        imagePath: fixture.image.path,
        devices: ["/dev/disk94", "/dev/disk95"]
    )

    await #expect(throws: ServiceError.self) {
        try await ledger.cleanOrphan(runner: runner, executableURL: URL(fileURLWithPath: "/usr/bin/true"))
    }
    #expect(await runner.ejectTargets.isEmpty)
    #expect(FileManager.default.fileExists(atPath: fixture.ledgerURL.path))
}

@Test("corrupt ISO mount ledger is preserved without detaching a device")
func corruptDiskImageMountLedger() async throws {
    let fixture = try makeDiskImageLedgerFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    try FileManager.default.createDirectory(
        at: fixture.ledgerURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try Data("not-json".utf8).write(to: fixture.ledgerURL)
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o600],
        ofItemAtPath: fixture.ledgerURL.path
    )
    let ledger = try DiskImageMountLedger(
        ledgerURL: fixture.ledgerURL,
        allowedImagesRoot: fixture.images
    )
    let runner = DiskImageStateRunner(imagePath: fixture.image.path, device: "/dev/disk97s1")

    await #expect(throws: DecodingError.self) {
        try await ledger.cleanOrphan(
            runner: runner,
            executableURL: URL(fileURLWithPath: "/usr/bin/true")
        )
    }
    #expect(FileManager.default.fileExists(atPath: fixture.ledgerURL.path))
    #expect(await runner.ejectTargets.isEmpty)
}

@Test("malformed hdiutil state preserves the ISO recovery ledger")
func malformedDiskImageAttachmentStatePreservesLedger() async throws {
    let fixture = try makeDiskImageLedgerFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let ledger = try DiskImageMountLedger(
        ledgerURL: fixture.ledgerURL,
        allowedImagesRoot: fixture.images
    )
    try ledger.recordProvisional(imageURL: fixture.image)

    await #expect(throws: ServiceError.self) {
        try await ledger.cleanOrphan(
            runner: MalformedDiskImageStateRunner(imagePath: fixture.image.path),
            executableURL: URL(fileURLWithPath: "/usr/bin/hdiutil")
        )
    }
    #expect(FileManager.default.fileExists(atPath: fixture.ledgerURL.path))
}

@Test("ISO mount ledger rejects non-private permissions before reading state")
func diskImageMountLedgerRejectsWrongPermissions() throws {
    let fixture = try makeDiskImageLedgerFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    try FileManager.default.createDirectory(
        at: fixture.ledgerURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try JSONEncoder().encode(DiskImageMountRecord(
        imagePath: fixture.image.path,
        deviceIdentifier: nil,
        mountPoint: nil,
        createdAt: Date()
    )).write(to: fixture.ledgerURL)
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o644],
        ofItemAtPath: fixture.ledgerURL.path
    )

    #expect(throws: ServiceError.self) {
        _ = try DiskImageMountLedger(
            ledgerURL: fixture.ledgerURL,
            allowedImagesRoot: fixture.images
        )
    }
}

@Test("ISO mount ledger rejects a file owned by another expected identity")
func diskImageMountLedgerRejectsWrongOwner() throws {
    let fixture = try makeDiskImageLedgerFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let ledger = try DiskImageMountLedger(
        ledgerURL: fixture.ledgerURL,
        allowedImagesRoot: fixture.images
    )
    try ledger.recordProvisional(imageURL: fixture.image)

    #expect(throws: ServiceError.self) {
        _ = try DiskImageMountLedger(
            ledgerURL: fixture.ledgerURL,
            allowedImagesRoot: fixture.images,
            ownerUserID: geteuid() &+ 1
        )
    }
}

@Test("ISO mount ledger rejects an extended access-control list")
func diskImageMountLedgerRejectsExtendedACL() throws {
    let fixture = try makeDiskImageLedgerFixture()
    defer { try? FileManager.default.removeItem(at: fixture.root) }
    let ledger = try DiskImageMountLedger(
        ledgerURL: fixture.ledgerURL,
        allowedImagesRoot: fixture.images
    )
    try ledger.recordProvisional(imageURL: fixture.image)

    let chmodProcess = Process()
    chmodProcess.executableURL = URL(fileURLWithPath: "/bin/chmod")
    chmodProcess.arguments = [
        "+a",
        "everyone allow read",
        fixture.ledgerURL.path,
    ]
    try chmodProcess.run()
    chmodProcess.waitUntilExit()
    #expect(chmodProcess.terminationStatus == 0)

    #expect(throws: ServiceError.self) {
        _ = try DiskImageMountLedger(
            ledgerURL: fixture.ledgerURL,
            allowedImagesRoot: fixture.images
        )
    }
}

@Test("ISO mounting disables automatic handling and stays in a private root")
func privateReadOnlyISOMount() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let staging = root.appendingPathComponent("private-mounts", isDirectory: true)
    let imageURL = root.appendingPathComponent("image.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner()
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: staging,
        mountStateValidator: { _, _ in }
    )
    let mounted = try await mounter.mountReadOnly(imageURL: imageURL)
    #expect(mounted.deviceIdentifier == "/dev/disk98")
    #expect(mounted.mountPoint.deletingLastPathComponent() == staging)
    let attach = await runner.commands.first(where: {
        $0.executable.path == "/usr/sbin/diskutil"
            && $0.arguments.prefix(2) == ["image", "attach"]
            && !$0.arguments.contains("-help")
    })
    #expect(attach?.arguments.contains("--readOnly") == true)
    #expect(attach?.arguments.contains("--noMount") == true)
    #expect(attach?.arguments.contains("--plist") == true)
    let filesystemMount = await runner.commands.first(where: {
        $0.executable.path == "/sbin/mount_cd9660"
    })
    #expect(filesystemMount?.arguments.contains("rdonly,nobrowse,nodev,noexec,nosuid,noowners,quarantine") == true)
    #expect(filesystemMount?.arguments.contains("/dev/disk98s1") == true)
    let permissions = try FileManager.default.attributesOfItem(atPath: staging.path)[.posixPermissions] as? NSNumber
    #expect(permissions?.intValue == 0o700)

    try await mounter.unmount(mounted)
    let commands = await runner.commands
    #expect(commands.contains(where: {
        $0.executable.path == "/sbin/umount" && $0.arguments == [mounted.mountPoint.path]
    }))
    #expect(commands.contains(where: {
        $0.executable.path == "/usr/sbin/diskutil" && $0.arguments == ["eject", "/dev/disk98"]
    }))
}

@Test("ISO mounting falls back from ISO9660 to UDF on the exact read-only attachment")
func privateReadOnlyUDFMount() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("windows.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner(successfulFilesystemPath: "/sbin/mount_udf")
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: root.appendingPathComponent("mounts", isDirectory: true),
        mountStateValidator: { _, _ in }
    )

    let mounted = try await mounter.mountReadOnly(imageURL: imageURL)
    let commands = await runner.commands
    let cdIndex = try #require(commands.firstIndex(where: { $0.executable.path == "/sbin/mount_cd9660" }))
    let udfIndex = try #require(commands.firstIndex(where: { $0.executable.path == "/sbin/mount_udf" }))
    #expect(cdIndex < udfIndex)
    #expect(commands[udfIndex].arguments.contains("/dev/disk98s1"))
    try await mounter.unmount(mounted)
}

@Test("ISO detach waits for the exact association to disappear after eject")
func privateReadOnlyISODetachWaitsForAssociationRemoval() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("delayed-eject.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner(ejectAssociationLagChecks: 2)
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: root.appendingPathComponent("mounts", isDirectory: true),
        mountStateValidator: { _, _ in }
    )

    let mounted = try await mounter.mountReadOnly(imageURL: imageURL)
    try await mounter.unmount(mounted)

    #expect(await runner.postEjectAssociationChecks == 3)
}

@Test("ISO detach bounds permanently malformed post-eject hdiutil snapshots")
func privateReadOnlyISODetachBoundsMalformedAssociationSnapshots() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("malformed-after-eject.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner(
        permanentlyMalformedPostEjectAssociationSnapshots: true
    )
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: root.appendingPathComponent("mounts", isDirectory: true),
        mountStateValidator: { _, _ in }
    )

    let mounted = try await mounter.mountReadOnly(imageURL: imageURL)
    let clock = ContinuousClock()
    let started = clock.now
    await #expect(throws: ServiceError.self) {
        try await mounter.unmount(mounted)
    }
    let elapsed = started.duration(to: clock.now)
    let postEjectChecks = await runner.postEjectAssociationChecks
    let postEjectTimeouts = await runner.postEjectAssociationTimeouts

    #expect(postEjectChecks > 0)
    #expect(postEjectChecks <= 50)
    #expect(postEjectTimeouts.count == postEjectChecks)
    #expect(postEjectTimeouts.allSatisfy { $0 > .zero && $0 <= .seconds(5) })
    // Cooperative test scheduling can delay a 100 ms sleep while the full
    // suite saturates the executor. Keep only a broad anti-hang wall bound;
    // command count and each remaining-deadline timeout are deterministic.
    #expect(elapsed < .seconds(30))
}

@Test("ISO association validation retries a transient process-global hdiutil snapshot")
func privateReadOnlyISOMountRetriesTransientAssociationSnapshot() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("transient-association.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner(transientMalformedAssociationChecks: 2)
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: root.appendingPathComponent("mounts", isDirectory: true),
        mountStateValidator: { _, _ in }
    )

    let mounted = try await mounter.mountReadOnly(imageURL: imageURL)
    #expect(await runner.malformedAssociationChecksReturned == 2)
    try await mounter.unmount(mounted)
}

@Test("advertised UDF media bypasses a mountable but incomplete ISO9660 bridge")
func advertisedUDFMountBypassesISOBridge() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("windows.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner(
        attachmentEntities: [("disk98", 0)],
        successfulFilesystemPath: "/sbin/mount_udf",
        additionalSuccessfulFilesystemPaths: ["/sbin/mount_cd9660"],
        filesystemType: "udf"
    )
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: root.appendingPathComponent("mounts", isDirectory: true),
        mountStateValidator: { _, _ in }
    )

    let mounted = try await mounter.mountReadOnly(imageURL: imageURL)
    let filesystemCommands = await runner.commands.filter {
        $0.executable.path == "/sbin/mount_cd9660" || $0.executable.path == "/sbin/mount_udf"
    }
    #expect(filesystemCommands.map(\.executable.path) == ["/sbin/mount_udf"])
    try await mounter.unmount(mounted)
}

@Test("advertised ISO9660 media keeps ISO9660 ahead of a mountable UDF alternative")
func advertisedISO9660MountKeepsNativeFilesystem() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("linux.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner(
        successfulFilesystemPath: "/sbin/mount_cd9660",
        additionalSuccessfulFilesystemPaths: ["/sbin/mount_udf"],
        filesystemType: "cd9660"
    )
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: root.appendingPathComponent("mounts", isDirectory: true),
        mountStateValidator: { _, _ in }
    )

    let mounted = try await mounter.mountReadOnly(imageURL: imageURL)
    let filesystemCommands = await runner.commands.filter {
        $0.executable.path == "/sbin/mount_cd9660" || $0.executable.path == "/sbin/mount_udf"
    }
    #expect(filesystemCommands.map(\.executable.path) == ["/sbin/mount_cd9660"])
    try await mounter.unmount(mounted)
}

@Test("ISO mounting rejects ambiguous whole devices for ledger recovery")
func ambiguousWholeDiskImageMountFailsClosed() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("ambiguous.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner(attachmentEntities: [("disk98", 0), ("disk99", 0)])
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: root.appendingPathComponent("mounts", isDirectory: true),
        mountStateValidator: { _, _ in }
    )

    await #expect(throws: ServiceError.self) {
        try await mounter.mountReadOnly(imageURL: imageURL)
    }
    #expect(await runner.commands.allSatisfy { $0.executable.path != "/sbin/mount_cd9660" })
}

@Test("an unrelated ambiguous hdiutil association does not block the exact ISO")
func unrelatedAmbiguousDiskImageAssociationIsIgnored() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("exact.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner(
        additionalAssociations: [
            .init(imagePath: "/System/Library/AssetsV2/unrelated.dmg", devices: ["disk90", "disk91"]),
        ]
    )
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: root.appendingPathComponent("mounts", isDirectory: true),
        mountStateValidator: { _, _ in }
    )

    let mounted = try await mounter.mountReadOnly(imageURL: imageURL)
    #expect(mounted.deviceIdentifier == "/dev/disk98")
    try await mounter.unmount(mounted)
}

@Test("ISO mount validation failure unmounts and ejects the exact attachment")
func invalidPrivateISOMountIsCleanedUp() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("invalid-state.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner()
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: root.appendingPathComponent("mounts", isDirectory: true),
        mountStateValidator: { _, _ in
            throw ServiceError.importFailed("synthetic unsafe mount")
        }
    )

    await #expect(throws: ServiceError.self) {
        try await mounter.mountReadOnly(imageURL: imageURL)
    }
    let commands = await runner.commands
    #expect(commands.contains(where: { $0.executable.path == "/sbin/umount" }))
    #expect(commands.contains(where: {
        $0.executable.path == "/usr/sbin/diskutil" && $0.arguments == ["eject", "/dev/disk98"]
    }))
}

@Test("cancellation after ISO attachment still ejects the exact whole device")
func cancelledPrivateISOMountIsCleanedUp() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("cancelled.iso")
    try Data().write(to: imageURL)
    let runner = CancellingMountCommandRunner()
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: root.appendingPathComponent("mounts", isDirectory: true),
        mountStateValidator: { _, _ in }
    )

    let operation = Task { try await mounter.mountReadOnly(imageURL: imageURL) }
    await runner.waitUntilMountStarted()
    operation.cancel()
    await #expect(throws: CancellationError.self) { try await operation.value }
    #expect(await runner.unmountTargets.count == 1)
    #expect(await runner.ejectTargets == ["/dev/disk98"])
}

@Test("ISO attach errors remove the unused private mount directory")
func failedISOAttachRemovesPrivateDirectory() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let staging = root.appendingPathComponent("mounts", isDirectory: true)
    let imageURL = root.appendingPathComponent("attach-error.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner(attachThrows: true)
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: staging,
        mountStateValidator: { _, _ in }
    )

    await #expect(throws: CancellationError.self) {
        try await mounter.mountReadOnly(imageURL: imageURL)
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: staging.path).isEmpty)
}

@Test("an indeterminate attach error cleans a uniquely associated whole device")
func failedISOAttachCleansObservedSideEffect() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let staging = root.appendingPathComponent("mounts", isDirectory: true)
    let imageURL = root.appendingPathComponent("attach-side-effect.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner(attachThrows: true, attachAssociatesBeforeThrow: true)
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: staging,
        mountStateValidator: { _, _ in }
    )

    await #expect(throws: CancellationError.self) {
        try await mounter.mountReadOnly(imageURL: imageURL)
    }
    #expect(await runner.commands.contains(where: {
        $0.executable.path == "/usr/sbin/diskutil" && $0.arguments == ["eject", "/dev/disk98"]
    }))
    #expect(try FileManager.default.contentsOfDirectory(atPath: staging.path).isEmpty)
}

@Test("malformed diskutil entities fail closed and recover the exact image association")
func malformedISOAttachmentEntityFailsClosed() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("malformed.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner(
        attachmentEntities: [("disk98", 0), ("not-a-device", 0)],
        associationDevices: ["disk98", "disk98s1"]
    )
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: root.appendingPathComponent("mounts", isDirectory: true),
        mountStateValidator: { _, _ in }
    )

    await #expect(throws: ServiceError.self) {
        try await mounter.mountReadOnly(imageURL: imageURL)
    }
    let commands = await runner.commands
    #expect(commands.contains(where: {
        $0.executable.path == "/usr/sbin/diskutil" && $0.arguments == ["eject", "/dev/disk98"]
    }))
    #expect(commands.allSatisfy { $0.executable.path != "/sbin/mount_cd9660" })
}

@Test("ISO attachment requires an explicitly virtual whole device")
func ISOAttachmentRequiresVirtualDevice() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("missing-virtual.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner(virtualOrPhysical: nil)
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: root.appendingPathComponent("mounts", isDirectory: true),
        mountStateValidator: { _, _ in }
    )

    await #expect(throws: ServiceError.self) {
        try await mounter.mountReadOnly(imageURL: imageURL)
    }
    #expect(await runner.commands.contains(where: {
        $0.executable.path == "/usr/sbin/diskutil" && $0.arguments == ["eject", "/dev/disk98"]
    }))
}

@Test("ISO detach still ejects when exact unmount throws")
func ISOEjectContinuesAfterUnmountError() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("unmount-error.iso")
    try Data().write(to: imageURL)
    let runner = MountCommandRunner(unmountThrows: true)
    let mounter = SystemDiskImageMounter(
        runner: runner,
        diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
        cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
        udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
        unmountURL: URL(fileURLWithPath: "/sbin/umount"),
        stagingRoot: root.appendingPathComponent("mounts", isDirectory: true),
        mountStateValidator: { _, _ in }
    )

    let mounted = try await mounter.mountReadOnly(imageURL: imageURL)
    try await mounter.unmount(mounted)
    #expect(await runner.commands.contains(where: {
        $0.executable.path == "/usr/sbin/diskutil" && $0.arguments == ["eject", "/dev/disk98"]
    }))
}

@Test("ISO staging refuses broad or non-private existing roots")
func ISOStagingRootMustBePrivate() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let imageURL = root.appendingPathComponent("root-policy.iso")
    try Data().write(to: imageURL)
    let openRoot = root.appendingPathComponent("open-mounts", isDirectory: true)
    try FileManager.default.createDirectory(at: openRoot, withIntermediateDirectories: false)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: openRoot.path)

    for staging in [URL(fileURLWithPath: "/", isDirectory: true), openRoot] {
        let mounter = SystemDiskImageMounter(
            runner: MountCommandRunner(),
            diskutilURL: URL(fileURLWithPath: "/usr/sbin/diskutil"),
            cd9660MountURL: URL(fileURLWithPath: "/sbin/mount_cd9660"),
            udfMountURL: URL(fileURLWithPath: "/sbin/mount_udf"),
            unmountURL: URL(fileURLWithPath: "/sbin/umount"),
            stagingRoot: staging,
            mountStateValidator: { _, _ in }
        )
        await #expect(throws: ServiceError.self) {
            try await mounter.mountReadOnly(imageURL: imageURL)
        }
    }
    let permissions = try FileManager.default.attributesOfItem(atPath: openRoot.path)[.posixPermissions] as? NSNumber
    #expect(permissions?.intValue == 0o755)
}

@Test("capability negotiation advertises the owner-detached Windows SMB v22 surface")
func currentCapabilities() {
    let capabilities = BackendCapabilities(negotiatedVersion: BackendCapabilities.protocolVersion)
    #expect(capabilities.supportsProxyDHCP)
    #expect(capabilities.supportsWindowsSMB)
}

@Test("command timeout reaps a stubborn child")
func commandTimeoutCleanup() async {
    let runner = FoundationCommandRunner()
    await #expect(throws: ServiceError.self) {
        try await runner.run(
            executable: URL(fileURLWithPath: "/bin/sleep"),
            arguments: ["30"],
            timeout: .milliseconds(100)
        )
    }
}

@Test("command timeout reaps stubborn wrapper descendants")
func commandTimeoutReapsWrapperDescendants() async throws {
    let root = try makeTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: root) }
    let descendantPIDURL = root.appendingPathComponent("descendant.pid")
    let wrapperURL = root.appendingPathComponent("stubborn-wrapper.sh")
    try Data(
        """
        #!/bin/sh
        trap '' TERM INT
        (
          trap '' TERM INT
          exec /bin/sleep 30
        ) &
        descendant_pid=$!
        printf '%s\\n' "$descendant_pid" > "$1"
        wait "$descendant_pid"
        """.utf8
    ).write(to: wrapperURL)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: wrapperURL.path)

    let runner = FoundationCommandRunner()
    await #expect(throws: ServiceError.self) {
        try await runner.run(
            executable: wrapperURL,
            arguments: [descendantPIDURL.path],
            timeout: .seconds(1)
        )
    }

    let descendantPID = try #require(
        Int32(String(decoding: Data(contentsOf: descendantPIDURL), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines))
    )
    defer { _ = kill(descendantPID, SIGKILL) }
    for _ in 0..<40 where kill(descendantPID, 0) == 0 {
        try await Task.sleep(for: .milliseconds(50))
    }
    #expect(kill(descendantPID, 0) != 0 && errno == ESRCH)
}

@Test("command runner writes standard input and closes it")
func commandStandardInputIsDeliveredWithoutShell() async throws {
    let runner = FoundationCommandRunner()
    let result = try await runner.run(
        executable: URL(fileURLWithPath: "/bin/cat"),
        arguments: [],
        standardInput: Data("PXEase-stdin-test\n".utf8),
        timeout: .seconds(5)
    )
    #expect(result.status == 0)
    #expect(result.outputString == "PXEase-stdin-test\n")
}

@Test("command runner observes short child termination events")
func commandRunnerObservesShortChildTerminationEvents() async throws {
    let runner = FoundationCommandRunner()
    for _ in 0..<3 {
        let result = try await runner.run(
            executable: URL(fileURLWithPath: "/usr/bin/true"),
            arguments: [],
            timeout: .seconds(2)
        )
        #expect(result.status == 0)
    }
}

private actor StaticCommandRunner: CommandRunning {
    let result: CommandResult

    init(result: CommandResult) { self.result = result }

    func run(executable: URL, arguments: [String], timeout: Duration) async throws -> CommandResult {
        result
    }
}

private final class TestMonotonicClock: @unchecked Sendable {
    private let lock = NSLock()
    private var nanoseconds: UInt64 = 0

    func read() -> UInt64 { lock.withLock { nanoseconds } }

    func advance(seconds: UInt64) {
        lock.withLock { nanoseconds += seconds * 1_000_000_000 }
    }
}

private final class SyntheticMountState: @unchecked Sendable {
    private let lock = NSLock()
    private var mounted: Bool

    init(isMounted: Bool) {
        mounted = isMounted
    }

    var isMounted: Bool {
        lock.withLock { mounted }
    }

    func setMounted(_ value: Bool) {
        lock.withLock { mounted = value }
    }
}

private actor MalformedDiskImageStateRunner: CommandRunning {
    let imagePath: String

    init(imagePath: String) {
        self.imagePath = imagePath
    }

    func run(executable: URL, arguments: [String], timeout: Duration) async throws -> CommandResult {
        guard arguments == ["info", "-plist"] else {
            return CommandResult(status: 1, standardOutput: Data(), standardError: Data("unexpected".utf8))
        }
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["images": [["image-path": imagePath]]],
            format: .xml,
            options: 0
        )
        return CommandResult(status: 0, standardOutput: data, standardError: Data())
    }
}

private actor DiskImageStateRunner: CommandRunning {
    let imagePath: String
    private var devices: Set<String>
    private let mountState: SyntheticMountState?
    private(set) var ejectTargets: [String] = []
    private(set) var cleanupSequence: [String] = []
    private(set) var infoQueryCount = 0

    init(imagePath: String, device: String, mountState: SyntheticMountState? = nil) {
        self.imagePath = imagePath
        self.devices = [device]
        self.mountState = mountState
    }

    init(imagePath: String, devices: [String], mountState: SyntheticMountState? = nil) {
        self.imagePath = imagePath
        self.devices = Set(devices)
        self.mountState = mountState
    }

    func run(executable: URL, arguments: [String], timeout: Duration) async throws -> CommandResult {
        if arguments == ["info", "-plist"] {
            infoQueryCount += 1
            let images: [[String: Any]] = devices.sorted().map { device in
                [
                    "image-path": imagePath,
                    "system-entities": [
                        ["dev-entry": device],
                        ["dev-entry": "\(device)s1", "mount-point": "/Volumes/PXE-Test"],
                    ],
                ]
            }
            let data = try PropertyListSerialization.data(
                fromPropertyList: ["images": images],
                format: .xml,
                options: 0
            )
            return CommandResult(status: 0, standardOutput: data, standardError: Data())
        }
        if executable.path == "/sbin/umount" {
            cleanupSequence.append("umount")
            mountState?.setMounted(false)
            return CommandResult(status: 0, standardOutput: Data(), standardError: Data())
        }
        if arguments.first == "eject", let target = arguments.last {
            cleanupSequence.append("eject")
            ejectTargets.append(target)
            devices.remove(target)
            mountState?.setMounted(false)
            return CommandResult(status: 0, standardOutput: Data(), standardError: Data())
        }
        return CommandResult(status: 1, standardOutput: Data(), standardError: Data("unexpected".utf8))
    }
}

private actor MountCommandRunner: CommandRunning {
    struct Association: Sendable {
        let imagePath: String
        let devices: [String]
    }

    struct Invocation: Sendable {
        let executable: URL
        let arguments: [String]
    }

    private(set) var commands: [Invocation] = []
    let attachmentEntities: [(device: String, size: Int64)]
    let associationDevices: [String]
    let successfulFilesystemPaths: Set<String>
    let filesystemType: String?
    let virtualOrPhysical: String?
    let attachThrows: Bool
    let attachAssociatesBeforeThrow: Bool
    let unmountThrows: Bool
    let additionalAssociations: [Association]
    let ejectAssociationLagChecks: Int
    let permanentlyMalformedPostEjectAssociationSnapshots: Bool
    private var attachedImagePath = "/tmp/unknown.iso"
    private var isAttached = false
    private var ejectWasIssued = false
    private var remainingAssociationChecksAfterEject = 0
    private(set) var postEjectAssociationChecks = 0
    private(set) var postEjectAssociationTimeouts: [Duration] = []
    private var remainingMalformedAssociationChecks: Int
    private(set) var malformedAssociationChecksReturned = 0

    init(
        attachmentEntities: [(String, Int64)] = [("disk98", 0), ("disk98s1", 0)],
        associationDevices: [String]? = nil,
        successfulFilesystemPath: String = "/sbin/mount_cd9660",
        additionalSuccessfulFilesystemPaths: Set<String> = [],
        filesystemType: String? = nil,
        virtualOrPhysical: String? = "Virtual",
        attachThrows: Bool = false,
        attachAssociatesBeforeThrow: Bool = false,
        unmountThrows: Bool = false,
        additionalAssociations: [Association] = [],
        ejectAssociationLagChecks: Int = 0,
        transientMalformedAssociationChecks: Int = 0,
        permanentlyMalformedPostEjectAssociationSnapshots: Bool = false
    ) {
        self.attachmentEntities = attachmentEntities
        self.associationDevices = associationDevices ?? attachmentEntities.map(\.0)
        self.successfulFilesystemPaths = additionalSuccessfulFilesystemPaths.union([successfulFilesystemPath])
        self.filesystemType = filesystemType
        self.virtualOrPhysical = virtualOrPhysical
        self.attachThrows = attachThrows
        self.attachAssociatesBeforeThrow = attachAssociatesBeforeThrow
        self.unmountThrows = unmountThrows
        self.additionalAssociations = additionalAssociations
        self.ejectAssociationLagChecks = max(0, ejectAssociationLagChecks)
        self.permanentlyMalformedPostEjectAssociationSnapshots =
            permanentlyMalformedPostEjectAssociationSnapshots
        self.remainingMalformedAssociationChecks = max(
            0,
            transientMalformedAssociationChecks
        )
    }

    private func malformedAssociationSnapshot() throws -> CommandResult {
        CommandResult(
            status: 0,
            standardOutput: try PropertyListSerialization.data(
                fromPropertyList: [
                    "images": [["image-path": attachedImagePath]],
                ],
                format: .xml,
                options: 0
            ),
            standardError: Data()
        )
    }

    func run(executable: URL, arguments: [String], timeout: Duration) async throws -> CommandResult {
        commands.append(Invocation(executable: executable, arguments: arguments))
        if arguments == ["image", "attach", "-help"] {
            return CommandResult(
                status: 0,
                standardOutput: Data("--readOnly --noMount --plist".utf8),
                standardError: Data()
            )
        }
        if arguments.prefix(2) == ["image", "attach"] {
            attachedImagePath = arguments.last ?? attachedImagePath
            if attachAssociatesBeforeThrow { isAttached = true }
            if attachThrows { throw CancellationError() }
            isAttached = true
            let plist: [String: Any] = [
                "system-entities": attachmentEntities.map {
                    ["dev-entry": $0.device, "size": $0.size]
                },
            ]
            return CommandResult(
                status: 0,
                standardOutput: try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0),
                standardError: Data()
            )
        }
        if executable.path == "/usr/bin/hdiutil", arguments == ["info", "-plist"] {
            if remainingMalformedAssociationChecks > 0 {
                remainingMalformedAssociationChecks -= 1
                malformedAssociationChecksReturned += 1
                return try malformedAssociationSnapshot()
            }
            if ejectWasIssued {
                postEjectAssociationChecks += 1
                postEjectAssociationTimeouts.append(timeout)
                if permanentlyMalformedPostEjectAssociationSnapshots {
                    return try malformedAssociationSnapshot()
                }
                if remainingAssociationChecksAfterEject > 0 {
                    remainingAssociationChecksAfterEject -= 1
                } else {
                    isAttached = false
                }
            }
            var images: [[String: Any]] = isAttached
                ? [[
                    "image-path": attachedImagePath,
                    "system-entities": associationDevices.map { ["dev-entry": $0] },
                ]]
                : []
            images.append(contentsOf: additionalAssociations.map { association in
                [
                    "image-path": association.imagePath,
                    "system-entities": association.devices.map { ["dev-entry": $0] },
                ]
            })
            return CommandResult(
                status: 0,
                standardOutput: try PropertyListSerialization.data(
                    fromPropertyList: ["images": images],
                    format: .xml,
                    options: 0
                ),
                standardError: Data()
            )
        }
        if arguments == ["info", "-plist", "/dev/disk98"] {
            guard isAttached else {
                return CommandResult(status: 1, standardOutput: Data(), standardError: Data("not found".utf8))
            }
            var plist: [String: Any] = [
                "DeviceNode": "/dev/disk98",
                "WholeDisk": true,
                "Writable": false,
                "WritableMedia": false,
                "Size": 0,
            ]
            if let virtualOrPhysical {
                plist["VirtualOrPhysical"] = virtualOrPhysical
            }
            if let filesystemType {
                plist["FilesystemType"] = filesystemType
            }
            return CommandResult(
                status: 0,
                standardOutput: try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0),
                standardError: Data()
            )
        }
        if executable.path == "/sbin/mount_cd9660" || executable.path == "/sbin/mount_udf" {
            return CommandResult(
                status: successfulFilesystemPaths.contains(executable.path) ? 0 : 1,
                standardOutput: Data(),
                standardError: Data("unsupported filesystem".utf8)
            )
        }
        if executable.path == "/sbin/umount" {
            if unmountThrows { throw ServiceError.commandTimedOut(executable: executable.path) }
            return CommandResult(status: 0, standardOutput: Data(), standardError: Data())
        }
        if arguments.first == "eject" {
            ejectWasIssued = true
            remainingAssociationChecksAfterEject = ejectAssociationLagChecks
            if remainingAssociationChecksAfterEject == 0 {
                isAttached = false
            }
            return CommandResult(status: 0, standardOutput: Data(), standardError: Data())
        }
        return CommandResult(status: 1, standardOutput: Data(), standardError: Data("unexpected".utf8))
    }
}

private actor CancellingMountCommandRunner: CommandRunning {
    private(set) var mountStarted = false
    private(set) var ejectTargets: [String] = []
    private(set) var unmountTargets: [String] = []
    private var attachedImagePath = "/tmp/unknown.iso"
    private var isAttached = true
    private var isMounted = false
    private var mountStartedWaiters: [CheckedContinuation<Void, Never>] = []

    func waitUntilMountStarted() async {
        guard !mountStarted else { return }
        await withCheckedContinuation { continuation in
            mountStartedWaiters.append(continuation)
        }
    }

    func run(executable: URL, arguments: [String], timeout: Duration) async throws -> CommandResult {
        if arguments == ["image", "attach", "-help"] {
            return CommandResult(
                status: 0,
                standardOutput: Data("--readOnly --noMount --plist".utf8),
                standardError: Data()
            )
        }
        if arguments.prefix(2) == ["image", "attach"] {
            attachedImagePath = arguments.last ?? attachedImagePath
            isAttached = true
            let plist: [String: Any] = [
                "system-entities": [
                    ["dev-entry": "disk98", "size": 0],
                    ["dev-entry": "disk98s1", "size": 0],
                ],
            ]
            return CommandResult(
                status: 0,
                standardOutput: try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0),
                standardError: Data()
            )
        }
        if executable.path == "/usr/bin/hdiutil", arguments == ["info", "-plist"] {
            let images: [[String: Any]] = isAttached ? [[
                "image-path": attachedImagePath,
                "system-entities": [
                    ["dev-entry": "disk98"],
                    ["dev-entry": "disk98s1"],
                ],
            ]] : []
            return CommandResult(
                status: 0,
                standardOutput: try PropertyListSerialization.data(
                    fromPropertyList: ["images": images],
                    format: .xml,
                    options: 0
                ),
                standardError: Data()
            )
        }
        if arguments == ["info", "-plist", "/dev/disk98"] {
            guard isAttached else {
                return CommandResult(status: 1, standardOutput: Data(), standardError: Data("not found".utf8))
            }
            let plist: [String: Any] = [
                "DeviceNode": "/dev/disk98",
                "WholeDisk": true,
                "Writable": false,
                "WritableMedia": false,
                "VirtualOrPhysical": "Virtual",
                "Size": 0,
            ]
            return CommandResult(
                status: 0,
                standardOutput: try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0),
                standardError: Data()
            )
        }
        if executable.path == "/sbin/mount_cd9660" {
            mountStarted = true
            mountStartedWaiters.forEach { $0.resume() }
            mountStartedWaiters.removeAll()
            isMounted = true
            try await Task.sleep(for: .seconds(30))
            return CommandResult(status: 0, standardOutput: Data(), standardError: Data())
        }
        if executable.path == "/sbin/umount", let target = arguments.last {
            unmountTargets.append(target)
            isMounted = false
            return CommandResult(status: 0, standardOutput: Data(), standardError: Data())
        }
        if arguments.first == "eject", let target = arguments.last {
            ejectTargets.append(target)
            guard !isMounted else {
                return CommandResult(status: 1, standardOutput: Data(), standardError: Data("still mounted".utf8))
            }
            isAttached = false
            return CommandResult(status: 0, standardOutput: Data(), standardError: Data())
        }
        return CommandResult(status: 1, standardOutput: Data(), standardError: Data("unexpected".utf8))
    }
}

private actor RecordingCommandRunner: CommandRunning {
    struct Invocation: Sendable {
        var executable: URL
        var arguments: [String]
    }
    private(set) var commands: [Invocation] = []
    private var records: [String: (path: String, smbName: String)] = [:]

    init(seedRecords: [String: (String, String)] = [:]) {
        records = Dictionary(uniqueKeysWithValues: seedRecords.map { (key: $0.key, value: ($0.value.0, $0.value.1)) })
    }

    func run(executable: URL, arguments: [String], timeout: Duration) async throws -> CommandResult {
        commands.append(Invocation(executable: executable, arguments: arguments))
        if arguments.first == "-a",
           let path = value(after: "-a", in: arguments),
           let name = value(after: "-n", in: arguments) {
            records[name] = (path, name)
            return CommandResult(status: 0, standardOutput: Data(), standardError: Data())
        }
        if arguments.first == "-r", let name = arguments.dropFirst().first {
            records.removeValue(forKey: name)
            return CommandResult(status: 0, standardOutput: Data(), standardError: Data())
        }
        if arguments == ["-l", "-f", "json"] {
            var object: [String: Any] = [:]
            for (name, record) in records {
                object[name] = [
                    "path": record.path,
                    "smb_name": record.smbName,
                    "smb_guest_access": 0,
                    "smb_read_only": 1,
                    "smb_sealed": 1,
                    "smb_shared": 1,
                ]
            }
            return CommandResult(
                status: 0,
                standardOutput: try JSONSerialization.data(withJSONObject: object),
                standardError: Data()
            )
        }
        return CommandResult(status: 1, standardOutput: Data(), standardError: Data("unexpected command".utf8))
    }

    private func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}

private func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("PXEServiceKitTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private struct DiskImageLedgerFixture {
    let root: URL
    let images: URL
    let image: URL
    let ledgerURL: URL
}

private func makeDiskImageLedgerFixture() throws -> DiskImageLedgerFixture {
    let root = try makeTemporaryDirectory()
    let images = root.appendingPathComponent("Library/Images", isDirectory: true)
    try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
    let image = images.appendingPathComponent("\(UUID().uuidString).iso")
    try Data("iso".utf8).write(to: image)
    return DiskImageLedgerFixture(
        root: root,
        images: images,
        image: image,
        ledgerURL: root.appendingPathComponent("State/iso-mount.json")
    )
}

private func testSHA256(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}
