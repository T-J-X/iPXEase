import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Windows worker enrollment and retained-job proposal")
struct WindowsServicingWorkflowTests {
    @Test("Enrollment preserves reviewed public material across restart without running SSH or inference")
    func passiveEnrollmentRoundTrip() async throws {
        let fixture = try WorkflowFixture(); defer { fixture.close() }
        let workflow = try WindowsServicingWorkflow(library: fixture.library, root: fixture.root, runner: NeverRunSSH())
        let before = try await workflow.status()
        #expect(before.enrollment == nil)
        try await workflow.enroll(fixture.request)
        let restored = try WindowsServicingWorkflow(library: fixture.library, root: fixture.root, runner: NeverRunSSH())
        let status = try await restored.status()
        #expect(status.enrollment?.hostAlias == fixture.request.hostAlias)
        #expect(status.enrollment?.publicKeySHA256 == fixture.request.publicKeySHA256)
        #expect(!status.isBusy)
        #expect(status.candidates.isEmpty)
    }

    @Test("A changed public-key file cannot become an enrolled worker")
    func changedReviewMaterialRejects() async throws {
        let fixture = try WorkflowFixture(); defer { fixture.close() }
        let workflow = try WindowsServicingWorkflow(library: fixture.library, root: fixture.root, runner: NeverRunSSH())
        try Data(repeating: 0, count: 32).write(to: fixture.request.publicKeyFileURL)
        await #expect(throws: WindowsServicingError.sourceChanged) { try await workflow.enroll(fixture.request) }
        #expect(try await workflow.status().enrollment == nil)
    }

    @Test("Only a pre-transfer retained job allows same-endpoint verification repair", arguments: [false, true])
    func verificationRepairNeverResetsCleanup(transferAdmitted: Bool) async throws {
        let fixture = try WorkflowFixture(); defer { fixture.close() }
        let workflow = try WindowsServicingWorkflow(library: fixture.library, root: fixture.root, runner: NeverRunSSH())
        try await workflow.enroll(fixture.request)
        let privateStore = try WindowsServicingPrivateStore(root: fixture.root)
        let challenge = WindowsServicingWorkerChallenge(jobID: UUID(), nonce: UUID(), manifestSHA256: String(repeating: "b", count: 64))
        var operation = WindowsServicingOperationReview(jobID: challenge.jobID, phase: .cleanupRequired,
            challenge: challenge, manifestSHA256: challenge.manifestSHA256)
        operation.transferAdmitted = transferAdmitted
        try privateStore.write(operation, name: "operation.json")
        let restored = try WindowsServicingWorkflow(library: fixture.library, root: fixture.root, runner: NeverRunSSH())
        let status = try await restored.status()
        #expect(status.isBusy)
        #expect(status.isVerificationRepairAllowed == !transferAdmitted)
        if transferAdmitted {
            await #expect(throws: WindowsServicingError.busy) { try await restored.enroll(fixture.request) }
        } else {
            try await restored.enroll(fixture.request)
        }
        let after = try await restored.status()
        #expect(after.operation?.challenge == challenge)
        #expect(after.operation?.phase == .cleanupRequired)
        #expect(after.isBusy)
    }

    @Test("Restart before nonce reservation can reconcile locally, without claiming worker cleanup")
    func noDispatchRecovery() async throws {
        let fixture = try WorkflowFixture(); defer { fixture.close() }
        let workflow = try WindowsServicingWorkflow(library: fixture.library, root: fixture.root, runner: NeverRunSSH())
        try await workflow.enroll(fixture.request)
        let privateStore = try WindowsServicingPrivateStore(root: fixture.root)
        let record = WindowsServicingOperationReview(jobID: UUID(), phase: .preparing, manifestSHA256: String(repeating: "a", count: 64))
        try privateStore.write(record, name: "operation.json")
        let restored = try WindowsServicingWorkflow(library: fixture.library, root: fixture.root, runner: NeverRunSSH())
        #expect(try await restored.status().isBusy)
        try await restored.reconcile()
        let after = try await restored.status()
        #expect(!after.isBusy)
        #expect(after.operation?.phase == .failed)
        #expect(after.operation?.message?.contains("No worker request was dispatched") == true)
    }
}

private struct WorkflowFixture {
    let parent: URL
    let root: URL
    let library: ManagedLibrary
    let request: WindowsServicingEnrollmentRequest
    init() throws {
        // Foundation can standardize physical /private/var temporary paths
        // back to the /var symlink. Keep the production no-follow checks and
        // use the established physical user-cache fixture root instead.
        let cache = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask,
                                                appropriateFor: nil, create: true)
        guard let physicalPath = realpath(cache.path, nil) else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        let physicalCache = URL(fileURLWithPath: String(cString: physicalPath), isDirectory: true)
        free(physicalPath)
        let parent = physicalCache.appendingPathComponent("IPXeaseSyntheticWorkerWorkflow-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        self.parent = parent; root = parent.appendingPathComponent("Servicing", isDirectory: true)
        library = try ManagedLibrary(root: parent.appendingPathComponent("Library"), mounter: nil, gemmaClassifier: nil)
        let key = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation
        let hostPin = Data("# synthetic reviewed SSH fixture; no real host\n".utf8)
        let stack = WindowsServicingWorkerStack(hostOSBuild: "synthetic", hostArchitecture: .x86_64, targetArchitecture: .x86_64,
            adkVersion: "synthetic", winPEVersion: "synthetic", dismVersion: "synthetic",
            dismExecutableSHA256: String(repeating: "1", count: 64), dismAPISHA256: String(repeating: "2", count: 64),
            signToolSHA256: String(repeating: "3", count: 64), patchEvidenceSHA256: String(repeating: "4", count: 64),
            compatibilityReviewSHA256: String(repeating: "5", count: 64))
        let policy = try WindowsServicingEncoding.data(WindowsServicingCompatibilityPolicy(schemaVersion: 1, approvedStacks: [stack]))
        let hostsURL = parent.appendingPathComponent("known-hosts"); try hostPin.write(to: hostsURL)
        let keyURL = parent.appendingPathComponent("worker-public.der"); try key.write(to: keyURL)
        let policyURL = parent.appendingPathComponent("compatibility.json"); try policy.write(to: policyURL)
        request = .init(hostAlias: "synthetic-worker", knownHostsFileURL: hostsURL, knownHostsSHA256: WindowsServicingEncoding.sha256(hostPin),
            publicKeyFileURL: keyURL, publicKeySHA256: WindowsServicingEncoding.sha256(key), signatureAlgorithm: .ed25519,
            compatibilityPolicyFileURL: policyURL, compatibilityPolicySHA256: WindowsServicingEncoding.sha256(policy))
    }
    func close() { try? FileManager.default.removeItem(at: parent) }
}
private struct NeverRunSSH: CommandRunningWithStandardInput {
    func run(executable: URL, arguments: [String], timeout: Duration) async throws -> CommandResult {
        Issue.record("Passive enrollment/recovery attempted an external command")
        throw WindowsServicingError.workerUnavailable
    }
    func run(executable: URL, arguments: [String], standardInput: Data, timeout: Duration) async throws -> CommandResult {
        Issue.record("Passive enrollment/recovery attempted a transfer")
        throw WindowsServicingError.workerUnavailable
    }
}
