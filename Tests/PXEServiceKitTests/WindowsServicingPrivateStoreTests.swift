import CryptoKit
import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit

@Suite("Durable unqualified Windows candidate proposal")
struct WindowsServicingPrivateStoreTests {
    @Test("Atomic private receipts round-trip and reject a replaced root or permissive destination")
    func privateReceiptIdentity() throws {
        let fixture = try WindowsServicingFixture(); defer { fixture.close() }
        let root = fixture.parent.appendingPathComponent("servicing", isDirectory: true)
        let store = try WindowsServicingPrivateStore(root: root)
        try store.write(["nonce": "synthetic"], name: "operation.json")
        #expect(try store.read([String: String].self, name: "operation.json") == ["nonce": "synthetic"])
        guard chmod(root.appendingPathComponent("operation.json").path, 0o644) == 0 else { throw WindowsServicingError.unsafeSource }
        #expect(throws: WindowsServicingError.unsafeSource) { try store.write(["nonce": "changed"], name: "operation.json") }
        try FileManager.default.moveItem(at: root, to: fixture.parent.appendingPathComponent("old-servicing"))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        #expect(throws: WindowsServicingError.unsafeSource) { try store.write(["nonce": "changed"], name: "operation.json") }
        #expect(try Data(contentsOf: fixture.parent.appendingPathComponent("input.wim")) == fixture.sourceBytes)
    }

    @Test("Candidate directory commit survives missing index without granting Ready")
    func candidateRecovery() async throws {
        let fixture = try WindowsServicingFixture(); defer { fixture.close() }
        let job = try await fixture.prepare()
        let candidate = try makeCandidate(job: job, fixture: fixture)
        let root = fixture.parent.appendingPathComponent("servicing", isDirectory: true)
        let store = try WindowsServicingPrivateStore(root: root, availableCapacity: { _ in 100 * 1_024 * 1_024 * 1_024 })
        let review = try await store.persistCandidate(candidate)
        #expect(review.requiresRequalification)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("candidates.json").path))
        let reloaded = try WindowsServicingPrivateStore(root: root)
        let recovered = try reloaded.candidateReceipts()
        #expect(recovered.map(\.id) == [review.id])
        let output = root.appendingPathComponent("Candidates/\(review.id.uuidString)/derived.wim")
        #expect(WindowsServicingEncoding.sha256(try Data(contentsOf: output)) == review.output.sha256)
        try reloaded.removeCandidate(id: review.id)
        #expect((try reloaded.candidateReceipts()).isEmpty)
        #expect(try Data(contentsOf: fixture.parent.appendingPathComponent("input.wim")) == fixture.sourceBytes)
    }

    @Test("Capacity and cancellation failure remove only the newly owned partial stage", arguments: [false, true])
    func failedCopyPreservesSource(cancel: Bool) async throws {
        let fixture = try WindowsServicingFixture(); defer { fixture.close() }
        let job = try await fixture.prepare()
        let candidate = try makeCandidate(job: job, fixture: fixture)
        let root = fixture.parent.appendingPathComponent("servicing", isDirectory: true)
        let store = try WindowsServicingPrivateStore(root: root, availableCapacity: { _ in cancel ? 100 * 1_024 * 1_024 * 1_024 : 0 })
        let task = Task {
            // Deterministically model an already-cancelled physical request;
            // avoid racing this small fixture against the test's next line.
            if cancel { withUnsafeCurrentTask { $0?.cancel() } }
            return try await store.persistCandidate(candidate)
        }
        await #expect(throws: (any Error).self) { try await task.value }
        #expect((try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Candidates").path)).isEmpty)
        #expect(try Data(contentsOf: fixture.parent.appendingPathComponent("input.wim")) == fixture.sourceBytes)
    }

    @Test("Discard recovery resumes a durable intent before rename or after partial unlink", arguments: [false, true])
    func interruptedDiscard(partialUnlink: Bool) async throws {
        let fixture = try WindowsServicingFixture(); defer { fixture.close() }
        let job = try await fixture.prepare()
        let result = try makeCandidate(job: job, fixture: fixture)
        let root = fixture.parent.appendingPathComponent("servicing", isDirectory: true)
        let store = try WindowsServicingPrivateStore(root: root, availableCapacity: { _ in 100 * 1_024 * 1_024 * 1_024 })
        let review = try await store.persistCandidate(result)
        let path = root.appendingPathComponent("Candidates/\(review.id.uuidString)", isDirectory: true)
        let receipt = try Data(contentsOf: path.appendingPathComponent("receipt.json"))
        var info = stat(); guard lstat(path.path, &info) == 0 else { throw WindowsServicingError.unsafeSource }
        try store.write(DiscardIntent(id: review.id, device: UInt64(info.st_dev), inode: UInt64(info.st_ino),
            receiptSHA256: WindowsServicingEncoding.sha256(receipt)), name: "candidate-deletion.json")
        if partialUnlink {
            let tombstone = root.appendingPathComponent("Candidates/.discard-\(review.id.uuidString)", isDirectory: true)
            try FileManager.default.moveItem(at: path, to: tombstone)
            try FileManager.default.removeItem(at: tombstone.appendingPathComponent("derived.wim"))
            try FileManager.default.removeItem(at: tombstone.appendingPathComponent("receipt.json"))
        }
        let restored = try WindowsServicingPrivateStore(root: root)
        #expect((try restored.candidateReceipts()).isEmpty)
        #expect((try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Candidates").path)).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("candidate-deletion.json").path))
        #expect(try Data(contentsOf: fixture.parent.appendingPathComponent("input.wim")) == fixture.sourceBytes)
    }

    @Test("Discard intent cannot adopt a rebound candidate directory")
    func reboundDiscardRejected() async throws {
        let fixture = try WindowsServicingFixture(); defer { fixture.close() }
        let job = try await fixture.prepare()
        let result = try makeCandidate(job: job, fixture: fixture)
        let root = fixture.parent.appendingPathComponent("servicing", isDirectory: true)
        let store = try WindowsServicingPrivateStore(root: root, availableCapacity: { _ in 100 * 1_024 * 1_024 * 1_024 })
        let review = try await store.persistCandidate(result)
        let path = root.appendingPathComponent("Candidates/\(review.id.uuidString)", isDirectory: true)
        let receipt = try Data(contentsOf: path.appendingPathComponent("receipt.json"))
        var info = stat(); guard lstat(path.path, &info) == 0 else { throw WindowsServicingError.unsafeSource }
        try store.write(DiscardIntent(id: review.id, device: UInt64(info.st_dev), inode: UInt64(info.st_ino),
            receiptSHA256: WindowsServicingEncoding.sha256(receipt)), name: "candidate-deletion.json")
        let retained = fixture.parent.appendingPathComponent("retained-candidate", isDirectory: true)
        try FileManager.default.moveItem(at: path, to: retained)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let foreign = Data("operator-owned replacement".utf8)
        try foreign.write(to: path.appendingPathComponent("keep.txt"))
        #expect(throws: WindowsServicingError.unsafeSource) { try WindowsServicingPrivateStore(root: root) }
        #expect(try Data(contentsOf: path.appendingPathComponent("keep.txt")) == foreign)
        #expect(try Data(contentsOf: retained.appendingPathComponent("receipt.json")) == receipt)
    }

    @Test("Cleanup refuses a rebound stage receipt and does not adopt unexpected files")
    func stageReceiptBound() throws {
        let fixture = try WindowsServicingFixture(); defer { fixture.close() }
        let root = fixture.parent.appendingPathComponent("servicing", isDirectory: true)
        let store = try WindowsServicingPrivateStore(root: root)
        let jobID = UUID(); let digest = String(repeating: "a", count: 64)
        let stage = root.appendingPathComponent("Candidates/.candidate-\(jobID.uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        var info = stat(); guard lstat(stage.path, &info) == 0 else { throw WindowsServicingError.unsafeSource }
        let marker = try JSONSerialization.data(withJSONObject: ["jobID": jobID.uuidString, "manifestSHA256": digest,
            "device": UInt64(info.st_dev), "inode": UInt64(info.st_ino)])
        try marker.write(to: stage.appendingPathComponent("ownership.json"))
        guard chmod(stage.appendingPathComponent("ownership.json").path, 0o400) == 0 else { throw WindowsServicingError.unsafeSource }
        let original = Data("unexpected operator content".utf8)
        try original.write(to: stage.appendingPathComponent("keep.txt"))
        #expect(throws: WindowsServicingError.unsafeSource) {
            try store.cleanupPendingCandidateStage(jobID: jobID, expectedManifestSHA256: String(repeating: "b", count: 64))
        }
        #expect(throws: WindowsServicingError.unsafeSource) {
            try store.cleanupPendingCandidateStage(jobID: jobID, expectedManifestSHA256: digest)
        }
        #expect(try Data(contentsOf: stage.appendingPathComponent("keep.txt")) == original)
    }

    private func makeCandidate(job: PreparedWindowsServicingJob, fixture: WindowsServicingFixture) throws -> WindowsServicingDerivedCandidate {
        let output = try fixture.derivedInput()
        let outputData = try Data(contentsOf: fixture.parent.appendingPathComponent("derived.wim"))
        let logBytes = Data("synthetic copy-only receipt; no real driver/signature/Windows proof".utf8)
        var logs: [String: FileHandle] = [:]
        var identities: [WindowsServicingFile] = []
        for name in ["dism.log", "driver-verification.json"] {
            let url = fixture.parent.appendingPathComponent(name); try logBytes.write(to: url)
            logs[name] = try FileHandle(forReadingFrom: url)
            identities.append(.init(relativePath: name, byteCount: Int64(logBytes.count), sha256: WindowsServicingEncoding.sha256(logBytes)))
        }
        let challenge = WindowsServicingWorkerChallenge(jobID: job.manifest.jobID, nonce: UUID(), manifestSHA256: job.manifestSHA256)
        let receipt = WindowsServicingWorkerResult(challenge: challenge, contextSHA256: String(repeating: "0", count: 64),
            inputSHA256Before: job.manifest.input.sha256, inputSHA256After: job.manifest.input.sha256,
            output: .init(relativePath: "derived.wim", byteCount: Int64(outputData.count), sha256: WindowsServicingEncoding.sha256(outputData)),
            target: job.manifest.target, signers: [], installedDrivers: [], logs: identities)
        let payload = try WindowsServicingEncoding.data(receipt)
        return .init(outputWIM: output, receipt: receipt, manifest: job.manifest,
            workerResultEnvelope: .init(payload: payload, signature: Data(repeating: 0, count: 64)),
            workerPublicKeySHA256: String(repeating: "0", count: 64), logs: logs,
            workerContextEnvelope: .init(payload: Data(), signature: Data()))
    }
}

private struct DiscardIntent: Codable {
    let id: UUID
    let device: UInt64
    let inode: UInt64
    let receiptSHA256: String
}
