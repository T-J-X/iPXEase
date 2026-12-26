import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Configured Windows SSH servicing proposal")
struct SSHWindowsServicingWorkerAdapterTests {
    @Test("Reviewed host-key bytes and fixed noninteractive command are bound before source transfer")
    func strictAuthenticationCommand() async throws {
        let fixture = try SSHProposalFixture(); defer { fixture.close() }
        let runner = SSHProposalRunner()
        let adapter = try SSHWindowsServicingWorkerAdapter(configuration: fixture.configuration, runner: runner)
        _ = try await adapter.authenticate(fixture.challenge)
        let calls = await runner.calls
        let call = try #require(calls.first)
        #expect(calls.count == 1)
        #expect(call.executable == "/usr/bin/ssh")
        #expect(call.arguments.contains("-oStrictHostKeyChecking=yes"))
        #expect(call.arguments.contains("-oBatchMode=yes"))
        #expect(call.arguments.contains("-oUpdateHostKeys=no"))
        #expect(call.arguments.contains("-oGlobalKnownHostsFile=/dev/null"))
        #expect(call.arguments.contains("-oNumberOfPasswordPrompts=0"))
        #expect(call.arguments.contains("-oControlPath=none"))
        #expect(call.arguments.contains("-oForwardAgent=no"))
        #expect(call.arguments.contains("-oPermitLocalCommand=no"))
        #expect(!call.arguments.contains(where: { $0.contains("accept-new") }))
        #expect(call.arguments.last == "pwsh.exe -NoProfile -NonInteractive -File C:/ProgramData/IPXease/Servicing/WindowsServicingWorker.ps1 -Action Authenticate -JobID \(fixture.challenge.jobID.uuidString) -Nonce \(fixture.challenge.nonce.uuidString) -ManifestSHA256 \(fixture.challenge.manifestSHA256)")
        #expect(call.standardInput == nil)
        let copiedPin = fixture.configuration.privateStagingRoot.appendingPathComponent(fixture.challenge.jobID.uuidString)
            .appendingPathComponent("reviewed-known-hosts")
        #expect(try Data(contentsOf: copiedPin) == fixture.pinBytes)
    }

    @Test("Changed reviewed host-key file prevents any SSH or media transfer")
    func changedPinRejects() async throws {
        let fixture = try SSHProposalFixture(); defer { fixture.close() }
        let runner = SSHProposalRunner()
        let adapter = try SSHWindowsServicingWorkerAdapter(configuration: fixture.configuration, runner: runner)
        try Data("unreviewed host key".utf8).write(to: fixture.configuration.reviewedKnownHosts)
        await #expect(throws: (any Error).self) { try await adapter.authenticate(fixture.challenge) }
        #expect(await runner.calls.isEmpty)
    }

    @Test("Aliases cannot inject arguments or remote shell text", arguments: ["-F", "worker;whoami", "worker\nexit", "$(id)", "worker host"])
    func invalidAliases(alias: String) throws {
        let fixture = try SSHProposalFixture(); defer { fixture.close() }
        var configuration = fixture.configuration; configuration.hostAlias = alias
        #expect(throws: SSHWindowsServicingError.invalidConfiguration) {
            try SSHWindowsServicingWorkerAdapter(configuration: configuration, runner: SSHProposalRunner())
        }
    }

    @Test("Failed authentication retains no owned local staging but preserves the reviewed pin")
    func failedAuthCleansOwnedLocalOnly() async throws {
        let fixture = try SSHProposalFixture(); defer { fixture.close() }
        let runner = SSHProposalRunner(status: 255)
        let adapter = try SSHWindowsServicingWorkerAdapter(configuration: fixture.configuration, runner: runner)
        await #expect(throws: SSHWindowsServicingError.authenticationFailed) { try await adapter.authenticate(fixture.challenge) }
        #expect(!FileManager.default.fileExists(atPath: fixture.configuration.privateStagingRoot.appendingPathComponent(fixture.challenge.jobID.uuidString).path))
        #expect(try Data(contentsOf: fixture.configuration.reviewedKnownHosts) == fixture.pinBytes)
    }

    @Test("Authentication cannot adopt or delete a replacement at its former staging path", arguments: [Int32(0), Int32(255)])
    func failedAuthRejectsReplacedRoot(status: Int32) async throws {
        let fixture = try SSHProposalFixture(); defer { fixture.close() }
        let stage = fixture.root.appendingPathComponent(fixture.challenge.jobID.uuidString, isDirectory: true)
        let retained = fixture.root.appendingPathComponent("retained-authentication", isDirectory: true)
        let foreign = Data("replacement content must survive authentication failure".utf8)
        let runner = SSHProposalRunner(status: status, beforeResponse: {
            try FileManager.default.moveItem(at: stage, to: retained)
            try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try foreign.write(to: stage.appendingPathComponent("keep.txt"))
        })
        let adapter = try SSHWindowsServicingWorkerAdapter(configuration: fixture.configuration, runner: runner)
        await #expect(throws: (any Error).self) { try await adapter.authenticate(fixture.challenge) }
        #expect(try Data(contentsOf: stage.appendingPathComponent("keep.txt")) == foreign)
        #expect(try Data(contentsOf: retained.appendingPathComponent("reviewed-known-hosts")) == fixture.pinBytes)
    }
}

private struct SSHProposalFixture {
    let root: URL
    let pinBytes = Data("# synthetic reviewed key fixture; no real endpoint\n".utf8)
    let configuration: SSHWindowsServicingWorkerConfiguration
    let challenge = WindowsServicingWorkerChallenge(jobID: UUID(), nonce: UUID(), manifestSHA256: String(repeating: "a", count: 64))
    init() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("ipxease-ssh-proposal-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        self.root = root
        let pin = root.appendingPathComponent("reviewed-known-hosts")
        try pinBytes.write(to: pin); guard chmod(pin.path, 0o600) == 0 else { throw WindowsServicingError.unsafeSource }
        configuration = .init(hostAlias: "reviewed-windows-worker", reviewedKnownHosts: pin,
            knownHostsSHA256: WindowsServicingEncoding.sha256(pinBytes),
            enrolledWorkerPublicKeySHA256: String(repeating: "b", count: 64), privateStagingRoot: root)
    }
    func close() { try? FileManager.default.removeItem(at: root) }
}

private actor SSHProposalRunner: CommandRunningWithStandardInput {
    struct Call: Sendable { let executable: String; let arguments: [String]; let standardInput: Data? }
    private(set) var calls: [Call] = []
    private let status: Int32
    private let beforeResponse: @Sendable () throws -> Void
    init(status: Int32 = 0, beforeResponse: @escaping @Sendable () throws -> Void = {}) {
        self.status = status; self.beforeResponse = beforeResponse
    }
    func run(executable: URL, arguments: [String], timeout: Duration) async throws -> CommandResult {
        try response(executable, arguments, input: nil)
    }
    func run(executable: URL, arguments: [String], standardInput: Data, timeout: Duration) async throws -> CommandResult {
        try response(executable, arguments, input: standardInput)
    }
    private func response(_ executable: URL, _ arguments: [String], input: Data?) throws -> CommandResult {
        calls.append(.init(executable: executable.path, arguments: arguments, standardInput: input))
        try beforeResponse()
        let wire = try JSONSerialization.data(withJSONObject: ["payload": Data("synthetic transport-only envelope".utf8).base64EncodedString(),
            "signature": Data(repeating: 0, count: 64).base64EncodedString()])
        return .init(status: status, standardOutput: wire, standardError: Data())
    }
}
