import CryptoKit
import Foundation
import PXECore
import Security
import Testing
@testable import PXEServiceKit

@Suite("Windows servicing worker lifecycle proposal")
struct WindowsServicingWorkerCoordinatorTests {
    @Test("Unconfigured worker reports unavailable without granting servicing trust")
    func noConfiguredWorker() async throws {
        let fixture = try WindowsServicingFixture()
        defer { fixture.close() }
        let job = try await fixture.prepare()
        let coordinator = try WindowsServicingWorkerCoordinator()
        await #expect(throws: WindowsServicingError.workerUnavailable) {
            try await coordinator.service(job, deadline: Date().addingTimeInterval(5), validateSelection: { _ in })
        }
        #expect(!(await coordinator.isOccupied))
    }

    @Test("Only matching signed evidence and actual derived bytes produce an unqualified candidate")
    func acceptsBoundSyntheticEvidence() async throws {
        let fixture = try WindowsServicingFixture()
        defer { fixture.close() }
        let worker = SyntheticServicingWorker(fixture: fixture)
        let coordinator = try makeCoordinator(worker)
        let job = try await fixture.prepare()
        let result = try await coordinator.service(job, deadline: Date().addingTimeInterval(5), validateSelection: { _ in })
        #expect(result.requiresRequalification)
        #expect(result.receipt.inputSHA256After == fixture.inputSHA256)
        #expect(result.manifest.scope.profileID == fixture.scope.profileID)
        #expect(!(await coordinator.isOccupied))
        #expect(await coordinator.verifiedCompletion(jobID: job.manifest.jobID)?.workerPublicKeySHA256
            == WindowsServicingEncoding.sha256(worker.publicKey))
        #expect(try Data(contentsOf: fixture.parent.appendingPathComponent("input.wim")) == fixture.sourceBytes)
    }

    @Test("Wrong worker key, nonce and selected closure cannot be accepted",
          arguments: [SyntheticServicingWorker.Fault.key, .nonce, .closure])
    fileprivate func rejectsMismatchedWorkerEvidence(fault: SyntheticServicingWorker.Fault) async throws {
        let fixture = try WindowsServicingFixture()
        defer { fixture.close() }
        let worker = SyntheticServicingWorker(fixture: fixture, fault: fault)
        let coordinator = try makeCoordinator(worker)
        let job = try await fixture.prepare()
        await #expect(throws: (any Error).self) {
            try await coordinator.service(job, deadline: Date().addingTimeInterval(5), validateSelection: { _ in })
        }
        #expect(!(await coordinator.isOccupied))
    }

    @Test("Cancellation keeps admission through noncooperative service and physical cleanup")
    func cancellationRetainsPhysicalAdmission() async throws {
        let fixture = try WindowsServicingFixture()
        defer { fixture.close() }
        let worker = SyntheticServicingWorker(fixture: fixture, gated: true)
        let coordinator = try makeCoordinator(worker)
        let job = try await fixture.prepare()
        let task = Task { try await coordinator.service(job, deadline: Date().addingTimeInterval(10), validateSelection: { _ in }) }
        guard await wait({ await worker.serviceStarted }) else {
            await worker.releaseAll(); task.cancel(); _ = try? await task.value
            Issue.record("Synthetic service did not start within its bound"); return
        }
        task.cancel()
        #expect(await coordinator.isOccupied)
        await #expect(throws: WindowsServicingError.busy) {
            try await coordinator.service(job, deadline: Date().addingTimeInterval(5), validateSelection: { _ in })
        }
        await #expect(throws: WindowsServicingError.busy) { try await coordinator.reconcile() }
        await worker.releaseService()
        guard await wait({ await worker.completionStarted }) else {
            await worker.releaseAll(); _ = try? await task.value
            Issue.record("Physical completion did not begin within its bound"); return
        }
        #expect(await coordinator.isOccupied)
        await worker.releaseAll()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!(await coordinator.isOccupied))
        #expect(await worker.cancelCount == 1)
    }

    @Test("Unconfirmed physical cleanup retains admission until explicit authenticated reconciliation")
    func uncertainCleanupRequiresReconciliation() async throws {
        let fixture = try WindowsServicingFixture()
        defer { fixture.close() }
        let worker = SyntheticServicingWorker(fixture: fixture, fault: .cleanup)
        let coordinator = try makeCoordinator(worker)
        let job = try await fixture.prepare()
        await #expect(throws: WindowsServicingError.invalidWorkerEvidence) {
            try await coordinator.service(job, deadline: Date().addingTimeInterval(5), validateSelection: { _ in })
        }
        #expect(await coordinator.isOccupied)
        await worker.allowCleanup()
        try await coordinator.reconcile()
        #expect(!(await coordinator.isOccupied))
    }

    @Test("Deadline cancellation retains admission until physical provider completion")
    func deadlineDoesNotReleaseWorker() async throws {
        let fixture = try WindowsServicingFixture(); defer { fixture.close() }
        let worker = SyntheticServicingWorker(fixture: fixture, gated: true)
        let coordinator = try makeCoordinator(worker)
        let job = try await fixture.prepare()
        let task = Task { try await coordinator.service(job, deadline: Date().addingTimeInterval(0.2), validateSelection: { _ in }) }
        guard await wait({ await worker.cancelCount > 0 }) else {
            await worker.releaseAll(); task.cancel(); _ = try? await task.value
            Issue.record("Deadline did not request cancellation within its bound"); return
        }
        #expect(await coordinator.isOccupied)
        await #expect(throws: WindowsServicingError.busy) {
            try await coordinator.service(job, deadline: Date().addingTimeInterval(5), validateSelection: { _ in })
        }
        await worker.releaseAll()
        await #expect(throws: WindowsServicingError.deadlineExceeded) { try await task.value }
        #expect(!(await coordinator.isOccupied))
    }

    @Test("Stale authoritative selection prevents output return even after valid worker evidence")
    func staleSelectionRejectsCandidate() async throws {
        let fixture = try WindowsServicingFixture()
        defer { fixture.close() }
        let worker = SyntheticServicingWorker(fixture: fixture)
        let coordinator = try makeCoordinator(worker)
        let job = try await fixture.prepare()
        let fence = SelectionFence()
        await #expect(throws: WindowsServicingError.invalidSelection) {
            try await coordinator.service(job, deadline: Date().addingTimeInterval(5), validateSelection: { scope in
                try await fence.check(scope)
            })
        }
        #expect(!(await coordinator.isOccupied))
    }

    private func makeCoordinator(_ worker: SyntheticServicingWorker) throws -> WindowsServicingWorkerCoordinator {
        try .init(worker: worker, enrolledWorkerPublicKey: worker.publicKey,
                  approvedStacks: [SyntheticServicingWorker.stack])
    }
    private func wait(_ predicate: @Sendable () async -> Bool) async -> Bool {
        let limit = Date().addingTimeInterval(3)
        while Date() < limit {
            if await predicate() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }
    private actor SelectionFence {
        var calls = 0
        func check(_ scope: WindowsServicingScope) throws {
            calls += 1
            guard calls < 3, scope.catalogRevision == 17 else { throw WindowsServicingError.invalidSelection }
        }
    }

    @Test("RSA-PSS worker verification pins the exact 3072-bit key and rejects mismatched signatures",
          arguments: [RSAProposalWorker.Fault.none, .wrongKey, .pkcs1, .tamperedPayload])
    fileprivate func independentRSAContract(fault: RSAProposalWorker.Fault) async throws {
        let fixture = try WindowsServicingFixture(); defer { fixture.close() }
        let worker = try RSAProposalWorker(fault: fault)
        let coordinator = try WindowsServicingWorkerCoordinator(worker: worker, enrolledWorkerPublicKey: worker.publicKey,
            signatureAlgorithm: .rsaPSSSHA2563072, approvedStacks: [SyntheticServicingWorker.stack])
        let job = try await fixture.prepare()
        if fault == .none {
            await #expect(throws: WindowsServicingError.invalidOutput) {
                try await coordinator.service(job, deadline: Date().addingTimeInterval(5), validateSelection: { _ in })
            }
            #expect(await worker.serviceStarted)
            #expect(await coordinator.verifiedCompletion(jobID: job.manifest.jobID) != nil)
        } else {
            await #expect(throws: WindowsServicingError.invalidWorkerEvidence) {
                try await coordinator.service(job, deadline: Date().addingTimeInterval(5), validateSelection: { _ in })
            }
            #expect(!(await worker.serviceStarted))
        }
        #expect(!(await coordinator.isOccupied))
    }

    @Test("An RSA key with a different size cannot be enrolled")
    func rejectsDifferentRSAKeySize() throws {
        let key = try RSAProposalSigningKey(size: 2_048)
        #expect(throws: WindowsServicingError.invalidWorkerEvidence) {
            try WindowsServicingWorkerCoordinator(enrolledWorkerPublicKey: key.publicBytes,
                signatureAlgorithm: .rsaPSSSHA2563072)
        }
    }
}

/// Independent platform RSA generation/signing exercises the intentional CNG
/// wire contract. These ephemeral keys never enter Keychain or signer trust.
private final class RSAProposalSigningKey: @unchecked Sendable {
    let key: SecKey
    let publicBytes: Data
    init(size: Int = 3_072) throws {
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: size,
            kSecAttrIsPermanent: false]
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, nil),
              let publicKey = SecKeyCopyPublicKey(key),
              let data = SecKeyCopyExternalRepresentation(publicKey, nil) else { throw WindowsServicingError.invalidWorkerEvidence }
        self.key = key; publicBytes = data as Data
    }
    func sign(_ data: Data, pkcs1: Bool = false) throws -> Data {
        guard let result = SecKeyCreateSignature(key, pkcs1 ? .rsaSignatureMessagePKCS1v15SHA256 : .rsaSignatureMessagePSSSHA256,
            data as CFData, nil) else { throw WindowsServicingError.invalidWorkerEvidence }
        return result as Data
    }
}

private actor RSAProposalWorker: WindowsServicingWorkerAdapting {
    enum Fault: Sendable, Equatable { case none, wrongKey, pkcs1, tamperedPayload }
    nonisolated let publicKey: Data
    private let key: RSAProposalSigningKey
    private let fault: Fault
    private(set) var serviceStarted = false
    init(fault: Fault) throws { let key = try RSAProposalSigningKey(); self.key = key; publicKey = key.publicBytes; self.fault = fault }
    func authenticate(_ challenge: WindowsServicingWorkerChallenge) async throws -> WindowsServicingSignedEnvelope {
        let context = WindowsServicingWorkerContext(challenge: challenge, stack: SyntheticServicingWorker.stack,
            expiresAt: Int64(Date().timeIntervalSince1970) + 300)
        var data = try WindowsServicingEncoding.data(context)
        let signature = try (fault == .wrongKey ? RSAProposalSigningKey() : key).sign(data, pkcs1: fault == .pkcs1)
        if fault == .tamperedPayload { data.append(0x20) }
        return .init(payload: data, signature: signature)
    }
    func service(_ job: PreparedWindowsServicingJob, context: WindowsServicingWorkerContext) async throws -> WindowsServicingWorkerExchange {
        serviceStarted = true; throw WindowsServicingError.invalidOutput
    }
    func requestCancellation(_ challenge: WindowsServicingWorkerChallenge) async {}
    func physicalCompletion(_ challenge: WindowsServicingWorkerChallenge) async throws -> WindowsServicingSignedEnvelope {
        let data = try WindowsServicingEncoding.data(WindowsServicingPhysicalCompletion(challenge: challenge,
            disposition: .failed, processExitCode: 1, activeMountCount: 0))
        return .init(payload: data, signature: try key.sign(data))
    }
}

/// A test signing key authenticates synthetic protocol bytes only. This is not
/// a real signer receipt, installed Windows worker or DISM qualification result.
private actor SyntheticServicingWorker: WindowsServicingWorkerAdapting {
    enum Fault: Sendable, Equatable { case key, nonce, closure, cleanup }
    nonisolated let publicKey: Data
    nonisolated static let stack = WindowsServicingWorkerStack(hostOSBuild: "synthetic-Windows",
        hostArchitecture: .x86_64, targetArchitecture: .x86_64, adkVersion: "synthetic",
        winPEVersion: "synthetic", dismVersion: "synthetic", dismExecutableSHA256: String(repeating: "1", count: 64),
        dismAPISHA256: String(repeating: "6", count: 64), signToolSHA256: String(repeating: "7", count: 64),
        patchEvidenceSHA256: String(repeating: "2", count: 64), compatibilityReviewSHA256: String(repeating: "3", count: 64))
    private let key: Curve25519.Signing.PrivateKey
    private let fixture: WindowsServicingFixture
    private let fault: Fault?
    private var gated: Bool
    private var serviceGate: CheckedContinuation<Void, Never>?
    private var completionGate: CheckedContinuation<Void, Never>?
    private var serviceReleased = false
    private var completionReleased = false
    private var cleanupAllowed = false
    private(set) var serviceStarted = false
    private(set) var completionStarted = false
    private(set) var cancelCount = 0

    init(fixture: WindowsServicingFixture, fault: Fault? = nil, gated: Bool = false) {
        let key = Curve25519.Signing.PrivateKey()
        self.key = key; self.publicKey = key.publicKey.rawRepresentation
        self.fixture = fixture; self.fault = fault; self.gated = gated
    }
    func authenticate(_ challenge: WindowsServicingWorkerChallenge) async throws -> WindowsServicingSignedEnvelope {
        var challenge = challenge
        if fault == .nonce { challenge.nonce = UUID() }
        let context = WindowsServicingWorkerContext(challenge: challenge, stack: Self.stack,
            expiresAt: Int64(Date().timeIntervalSince1970) + 300)
        return try signed(context, wrongKey: fault == .key)
    }
    func service(_ job: PreparedWindowsServicingJob, context: WindowsServicingWorkerContext) async throws -> WindowsServicingWorkerExchange {
        serviceStarted = true
        if gated && !serviceReleased { await withCheckedContinuation { serviceGate = $0 } }
        let output = try fixture.derivedInput()
        let bytes = try Data(contentsOf: fixture.parent.appendingPathComponent("derived.wim"))
        let package = job.manifest.packages[0]
        let closure = fault == .closure ? String(repeating: "f", count: 64) : package.closureSHA256
        let now = Int64(Date().timeIntervalSince1970)
        let signer = WindowsServicingSignerProof(packageID: package.id, closureSHA256: closure,
            catalogSHA256: package.catalog.sha256, signerCertificateSHA256: String(repeating: "4", count: 64),
            rootCertificateSHA256: String(repeating: "5", count: 64), target: job.manifest.target,
            status: .verified, verificationPolicy: "kernel-mode-catalog-membership-target-os-v1",
            revocationCheckedAt: now, validUntil: now + 300)
        let installed = WindowsServicingInstalledDriverProof(packageID: package.id, closureSHA256: package.closureSHA256,
            publishedINF: "oem1.inf", hardwareIDs: package.hardwareIDs, target: job.manifest.target)
        var logs: [String: FileHandle] = [:]
        var logIdentities: [WindowsServicingFile] = []
        for name in ["dism.log", "driver-verification.json"] {
            let data = Data("synthetic evidence only".utf8)
            let url = fixture.parent.appendingPathComponent(name)
            try data.write(to: url); logs[name] = try FileHandle(forReadingFrom: url)
            logIdentities.append(.init(relativePath: name, byteCount: Int64(data.count), sha256: WindowsServicingEncoding.sha256(data)))
        }
        let receipt = WindowsServicingWorkerResult(challenge: context.challenge,
            contextSHA256: try WindowsServicingEncoding.digest(context), inputSHA256Before: job.manifest.input.sha256,
            inputSHA256After: job.manifest.input.sha256,
            output: .init(relativePath: "derived.wim", byteCount: Int64(bytes.count), sha256: WindowsServicingEncoding.sha256(bytes)),
            target: job.manifest.target, signers: [signer], installedDrivers: [installed], logs: logIdentities)
        return .init(result: try signed(receipt), outputWIM: output, logs: logs)
    }
    func requestCancellation(_ challenge: WindowsServicingWorkerChallenge) async { cancelCount += 1 }
    func physicalCompletion(_ challenge: WindowsServicingWorkerChallenge) async throws -> WindowsServicingSignedEnvelope {
        completionStarted = true
        if gated && !completionReleased { await withCheckedContinuation { completionGate = $0 } }
        return try signed(WindowsServicingPhysicalCompletion(challenge: challenge, disposition: .completed,
            processExitCode: 0, activeMountCount: fault == .cleanup && !cleanupAllowed ? 1 : 0))
    }
    func releaseService() { serviceReleased = true; serviceGate?.resume(); serviceGate = nil }
    func releaseAll() {
        releaseService(); completionReleased = true; completionGate?.resume(); completionGate = nil
    }
    func allowCleanup() { cleanupAllowed = true }
    private func signed<T: Encodable>(_ value: T, wrongKey: Bool = false) throws -> WindowsServicingSignedEnvelope {
        let data = try WindowsServicingEncoding.data(value)
        let signer = wrongKey ? Curve25519.Signing.PrivateKey() : key
        return .init(payload: data, signature: try signer.signature(for: data))
    }
}
