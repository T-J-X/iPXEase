import Foundation
import Testing
@testable import PXEServiceKit

@Suite("Explicit Windows capture Ethernet neighbor discovery")
struct WindowsCaptureNeighborResolverTests {
    private let binding = IPv4InterfaceBinding(
        interfaceName: "en7", address: "192.0.2.80", network: "192.0.2.0",
        netmask: "255.255.255.0", prefixLength: 24
    )

    @Test("A complete exact IP/interface row supplies the actual canonical unicast MAC", arguments: [
        "? (192.0.2.114) at 52:54:0:60:7:54 on en7 ifscope [ethernet]\n",
        "? (192.0.2.114) at 52:54:00:60:07:54 on en7\n",
        "? (192.0.2.114) at 52:54:00:60:07:54 on en7 [ethernet]\n",
    ])
    func discoversExactNeighbor(_ output: String) async throws {
        let runner = NeighborCommandFixture(results: [.success(output)])
        let result = try await WindowsCaptureNeighborResolver(runner: runner)
            .resolve(address: "192.0.2.114", binding: binding)
        #expect(result == "525400600754")
        let calls = await runner.calls
        #expect(calls.count == 1)
        #expect(calls.first?.executable.path == "/usr/sbin/arp")
        #expect(calls.first?.arguments == ["-n", "-i", "en7", "192.0.2.114"])
        let timeout = try #require(calls.first?.timeout)
        #expect(timeout > .zero && timeout <= .seconds(2))
    }

    @Test("Invalid, routed and special peers do not invoke any system command", arguments: [
        "192.0.2.80", "192.0.2.0", "192.0.2.255", "192.0.3.114",
        "0.0.0.0", "127.0.0.1", "224.0.0.1", "255.255.255.255",
        "192.000.2.114", "192.0.2.256", "192.0.2.114\n", "::ffff:192.0.2.114",
    ])
    func rejectsUnsafePeer(_ address: String) async throws {
        let runner = NeighborCommandFixture(results: [])
        #expect(try await WindowsCaptureNeighborResolver(runner: runner)
            .resolve(address: address, binding: binding) == nil)
        let calls = await runner.calls
        #expect(calls.isEmpty)
    }

    @Test("Malformed interface and subnet bindings cannot admit a lookup")
    func rejectsInvalidBinding() async throws {
        let invalid = [
            IPv4InterfaceBinding(interfaceName: "-a", address: binding.address, network: binding.network,
                                 netmask: binding.netmask, prefixLength: 24),
            IPv4InterfaceBinding(interfaceName: "en7\n", address: binding.address, network: binding.network,
                                 netmask: binding.netmask, prefixLength: 24),
            IPv4InterfaceBinding(interfaceName: "en7", address: binding.address, network: "192.0.3.0",
                                 netmask: binding.netmask, prefixLength: 24),
            IPv4InterfaceBinding(interfaceName: "en7", address: binding.address, network: binding.network,
                                 netmask: "255.0.255.0", prefixLength: 16),
            IPv4InterfaceBinding(interfaceName: "en7", address: binding.address, network: binding.network,
                                 netmask: binding.netmask, prefixLength: 16),
        ]
        for value in invalid {
            let runner = NeighborCommandFixture(results: [])
            #expect(try await WindowsCaptureNeighborResolver(runner: runner)
                .resolve(address: "192.0.2.114", binding: value) == nil)
            let calls = await runner.calls
            #expect(calls.isEmpty)
        }
    }

    @Test("Other interfaces, competing rows and unsupported MAC entries fail closed", arguments: [
        "? (192.0.2.115) at 52:54:0:60:7:54 on en7",
        "? (192.0.2.114) at 52:54:0:60:7:54 on en8",
        "? (192.0.2.114) at 52:54:0:60:7:54 on en7\n? (192.0.2.114) at 52:54:0:60:7:54 on en7",
        "? (192.0.2.114) at 52:54:0:60:7:54 on en7 permanent [ethernet]",
        "? (192.0.2.114) at 52:54:0:60:7:54 on en7 published (proxy only)",
        "? (192.0.2.114) at 52:54:0:60:7:54 on en7 ifscope [wifi]",
        "? (192.0.2.114) at ff:ff:ff:ff:ff:ff on en7",
        "? (192.0.2.114) at 01:00:5e:00:00:01 on en7",
        "? (192.0.2.114) at 00:00:00:00:00:00 on en7",
        "? (192.0.2.114) at 52:54:000:60:07:54 on en7",
        "? (192.0.2.114) at 52:54:gg:60:07:54 on en7",
        "? (192.0.2.114) at 52:54:00:60:07:54:99 on en7",
        "unbound 52:54:00:60:07:54",
        "? (192.0.2.114) at 52:54:0:60:7:54 on en7\0",
    ])
    func rejectsUnboundRows(_ output: String) async throws {
        let runner = NeighborCommandFixture(results: [.success(output)])
        #expect(try await WindowsCaptureNeighborResolver(runner: runner)
            .resolve(address: "192.0.2.114", binding: binding) == nil)
        let calls = await runner.calls
        #expect(calls.count == 1)
    }

    @Test("An initially incomplete neighbor may settle within a bounded lookup")
    func retriesIncompleteNeighbor() async throws {
        let runner = NeighborCommandFixture(results: [
            .success("? (192.0.2.114) at (incomplete) on en7 ifscope [ethernet]"),
            .success("? (192.0.2.114) at 52:54:0:60:7:54 on en7 ifscope [ethernet]"),
        ])
        #expect(try await WindowsCaptureNeighborResolver(runner: runner)
            .resolve(address: "192.0.2.114", binding: binding) == "525400600754")
        let calls = await runner.calls
        #expect(calls.count == 2)
    }

    @Test("Absent neighbors stop after three read-only attempts")
    func boundsAbsentNeighbor() async throws {
        let missing = CommandResult(status: 1, standardOutput: Data(), standardError: Data("no entry".utf8))
        let runner = NeighborCommandFixture(results: [missing, missing, missing])
        #expect(try await WindowsCaptureNeighborResolver(runner: runner)
            .resolve(address: "192.0.2.114", binding: binding) == nil)
        let calls = await runner.calls
        #expect(calls.count == 3)
    }

    @Test("Oversized or invalid UTF-8 output and command warnings are not authority")
    func rejectsUnusableOutput() async throws {
        let unusable = [
            CommandResult.success(String(repeating: "x", count: 4_097)),
            CommandResult(status: 0, standardOutput: Data([0xff]), standardError: Data()),
            CommandResult(status: 0,
                          standardOutput: Data("? (192.0.2.114) at 52:54:0:60:7:54 on en7".utf8),
                          standardError: Data("warning".utf8)),
        ]
        for result in unusable {
            let runner = NeighborCommandFixture(results: [result])
            #expect(try await WindowsCaptureNeighborResolver(runner: runner)
                .resolve(address: "192.0.2.114", binding: binding) == nil)
        }
    }

    @Test("Cancellation cannot return a discovered MAC or invoke a new command")
    func preservesCancellation() async throws {
        let runner = NeighborCommandFixture(results: [])
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await WindowsCaptureNeighborResolver(runner: runner)
                .resolve(address: "192.0.2.114", binding: binding)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        let calls = await runner.calls
        #expect(calls.isEmpty)
    }
}

private actor NeighborCommandFixture: CommandRunning {
    struct Call: Sendable {
        let executable: URL
        let arguments: [String]
        let timeout: Duration
    }
    private var results: [CommandResult]
    private(set) var calls: [Call] = []

    init(results: [CommandResult]) { self.results = results }

    func run(executable: URL, arguments: [String], timeout: Duration) async throws -> CommandResult {
        try Task.checkCancellation()
        calls.append(Call(executable: executable, arguments: arguments, timeout: timeout))
        guard !results.isEmpty else {
            throw ServiceError.invalidConfiguration("The inert neighbor fixture received an unexpected lookup.")
        }
        return results.removeFirst()
    }
}

private extension CommandResult {
    static func success(_ output: String) -> CommandResult {
        CommandResult(status: 0, standardOutput: Data(output.utf8), standardError: Data())
    }
}
