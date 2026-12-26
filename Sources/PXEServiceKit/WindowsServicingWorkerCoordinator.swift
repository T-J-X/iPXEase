import CryptoKit
import Foundation
import PXECore
import Security

/// Exact configured compatibility rows, populated only after a current review
/// of Microsoft's support matrix and actual worker tool/patch evidence. No
/// built-in row assumes that an ADK version or KB number implies compatibility.
public struct WindowsServicingWorkerStack: Codable, Hashable, Sendable {
    public var hostOSBuild: String
    public var hostArchitecture: MachineArchitecture
    public var targetArchitecture: MachineArchitecture
    public var adkVersion: String
    public var winPEVersion: String
    public var dismVersion: String
    public var dismExecutableSHA256: String
    public var dismAPISHA256: String
    public var signToolSHA256: String
    public var patchEvidenceSHA256: String
    public var compatibilityReviewSHA256: String
}

public struct WindowsServicingWorkerChallenge: Codable, Hashable, Sendable {
    public var jobID: UUID
    public var nonce: UUID
    public var manifestSHA256: String
}

public struct WindowsServicingWorkerContext: Codable, Hashable, Sendable {
    public var challenge: WindowsServicingWorkerChallenge
    public var stack: WindowsServicingWorkerStack
    public var expiresAt: Int64
}

public struct WindowsServicingSignerProof: Codable, Hashable, Sendable {
    public var packageID: UUID
    public var closureSHA256: String
    public var catalogSHA256: String
    public var signerCertificateSHA256: String
    public var rootCertificateSHA256: String
    public var target: WindowsServicingWIMTarget
    public var status: WindowsDriverTrustStatus
    public var verificationPolicy: String
    public var revocationCheckedAt: Int64
    public var validUntil: Int64
}

public struct WindowsServicingInstalledDriverProof: Codable, Hashable, Sendable {
    public var packageID: UUID
    public var closureSHA256: String
    public var publishedINF: String
    public var hardwareIDs: [String]
    public var target: WindowsServicingWIMTarget
}

public struct WindowsServicingWorkerResult: Codable, Hashable, Sendable {
    public var challenge: WindowsServicingWorkerChallenge
    public var contextSHA256: String
    public var inputSHA256Before: String
    public var inputSHA256After: String
    public var output: WindowsServicingFile
    public var target: WindowsServicingWIMTarget
    public var signers: [WindowsServicingSignerProof]
    public var installedDrivers: [WindowsServicingInstalledDriverProof]
    public var logs: [WindowsServicingFile]
}

public struct WindowsServicingPhysicalCompletion: Codable, Hashable, Sendable {
    public enum Disposition: String, Codable, Sendable { case completed, cancelled, failed }
    public var challenge: WindowsServicingWorkerChallenge
    public var disposition: Disposition
    public var processExitCode: Int32
    public var activeMountCount: Int
}

/// Signatures cover exact canonical payload bytes. Verification below pins the
/// key independently of the response; a caller's `.verified` enum is insufficient.
public struct WindowsServicingSignedEnvelope: Sendable {
    public var payload: Data
    public var signature: Data
    public init(payload: Data, signature: Data) { self.payload = payload; self.signature = signature }
}

public enum WindowsServicingWorkerSignatureAlgorithm: String, Codable, Sendable {
    case ed25519
    case rsaPSSSHA2563072
}

public struct WindowsServicingWorkerExchange: Sendable {
    public var result: WindowsServicingSignedEnvelope
    /// Adapter-owned newly derived files. Originals must never be returned as
    /// outputs or placed in worker cleanup. Coordinator independently hashes
    /// every borrowed descriptor before returning an unqualified candidate.
    public var outputWIM: FileHandle
    public var logs: [String: FileHandle]
}

/// Implemented by a separately enrolled Windows/WinPE adapter, never the root
/// PXE runner. The SSH adapter requires explicit reviewed enrollment; it never
/// provisions or auto-trusts an endpoint. Authentication precedes source transfer.
public protocol WindowsServicingWorkerAdapting: Sendable {
    func authenticate(_ challenge: WindowsServicingWorkerChallenge) async throws -> WindowsServicingSignedEnvelope
    func service(_ job: PreparedWindowsServicingJob, context: WindowsServicingWorkerContext) async throws -> WindowsServicingWorkerExchange
    func requestCancellation(_ challenge: WindowsServicingWorkerChallenge) async
    /// A transport error is not completion. This must attest physical process
    /// exit and owned WIM-mount cleanup; unresolved jobs stay reserved.
    func physicalCompletion(_ challenge: WindowsServicingWorkerChallenge) async throws -> WindowsServicingSignedEnvelope
}

public struct WindowsServicingDerivedCandidate: Sendable {
    public var outputWIM: FileHandle
    public var receipt: WindowsServicingWorkerResult
    public var manifest: WindowsServicingManifest
    public var workerResultEnvelope: WindowsServicingSignedEnvelope
    public var workerPublicKeySHA256: String
    public var logs: [String: FileHandle]
    public var workerContextEnvelope: WindowsServicingSignedEnvelope
    /// No automatic catalog insertion, boot publication or hardware acceptance.
    public var requiresRequalification: Bool { true }
}

/// Not Codable and not publicly constructible: cleanup authority is created
/// only after independent verification of the pinned worker's signature.
public struct VerifiedWindowsServicingPhysicalCompletion: Sendable {
    public let completion: WindowsServicingPhysicalCompletion
    public let workerPublicKeySHA256: String
    fileprivate init(completion: WindowsServicingPhysicalCompletion, workerPublicKeySHA256: String) {
        self.completion = completion; self.workerPublicKeySHA256 = workerPublicKeySHA256
    }
}

public actor WindowsServicingWorkerCoordinator {
    public typealias SelectionValidator = @Sendable (WindowsServicingScope) async throws -> Void
    private struct Active: Sendable {
        var challenge: WindowsServicingWorkerChallenge
        var requiresReconciliation = false
    }
    private let worker: (any WindowsServicingWorkerAdapting)?
    private let key: WindowsServicingWorkerVerificationKey?
    private let approvedStacks: Set<WindowsServicingWorkerStack>
    private var active: Active?
    private var verifiedCompletions: [UUID: VerifiedWindowsServicingPhysicalCompletion] = [:]
    public var isOccupied: Bool { active != nil }
    public func verifiedCompletion(jobID: UUID) -> VerifiedWindowsServicingPhysicalCompletion? { verifiedCompletions[jobID] }

    public init(
        worker: (any WindowsServicingWorkerAdapting)? = nil,
        enrolledWorkerPublicKey: Data? = nil,
        signatureAlgorithm: WindowsServicingWorkerSignatureAlgorithm = .ed25519,
        approvedStacks: Set<WindowsServicingWorkerStack> = []
    ) throws {
        guard approvedStacks.count <= 8 else { throw WindowsServicingError.unsupportedWorker }
        for stack in approvedStacks {
            guard stack.hostArchitecture == .x86_64, stack.targetArchitecture == .x86_64,
                  [stack.hostOSBuild, stack.adkVersion, stack.winPEVersion, stack.dismVersion]
                    .allSatisfy(WindowsServicingEncoding.boundedText),
                  [stack.dismExecutableSHA256, stack.dismAPISHA256, stack.signToolSHA256,
                   stack.patchEvidenceSHA256, stack.compatibilityReviewSHA256]
                    .allSatisfy(WindowsServicingEncoding.isDigest) else { throw WindowsServicingError.unsupportedWorker }
        }
        self.worker = worker
        self.key = try enrolledWorkerPublicKey.map { try WindowsServicingWorkerVerificationKey(data: $0, algorithm: signatureAlgorithm) }
        self.approvedStacks = approvedStacks
    }

    /// validateSelection must query current authoritative catalog and imported
    /// or authenticated hardware evidence. Scope DTOs never self-attest access.
    public func service(
        _ job: PreparedWindowsServicingJob, deadline: Date,
        validateSelection: @escaping SelectionValidator,
        didReserve: @escaping @Sendable (WindowsServicingWorkerChallenge) async throws -> Void = { _ in },
        didAuthorizeTransfer: @escaping @Sendable () async throws -> Void = {}
    ) async throws -> WindowsServicingDerivedCandidate {
        guard active == nil else { throw WindowsServicingError.busy }
        guard let worker, key != nil, !approvedStacks.isEmpty else { throw WindowsServicingError.workerUnavailable }
        try WindowsServicingEncoding.check(deadline)
        let challenge = WindowsServicingWorkerChallenge(jobID: job.manifest.jobID, nonce: UUID(), manifestSHA256: job.manifestSHA256)
        active = Active(challenge: challenge)
        var dispatched = false
        var completionConfirmed = false
        defer { if !dispatched || completionConfirmed { active = nil } }
        let relay = WindowsServicingCancellationRelay(worker: worker, challenge: challenge)
        do {
            try await validateSelection(job.manifest.scope)
            try await job.reverify(deadline: deadline)
            try await didReserve(challenge)
            dispatched = true
            let envelope = try await worker.authenticate(challenge)
            try WindowsServicingEncoding.check(deadline)
            let context = try decode(WindowsServicingWorkerContext.self, envelope: envelope)
            let now = Int64(Date().timeIntervalSince1970)
            guard context.challenge == challenge, approvedStacks.contains(context.stack),
                  context.stack.targetArchitecture == job.manifest.target.architecture,
                  context.expiresAt > now, context.expiresAt <= now + 3_600 else {
                throw WindowsServicingError.unsupportedWorker
            }
            try await validateSelection(job.manifest.scope)
            try WindowsServicingEncoding.check(deadline)
            try await didAuthorizeTransfer()
            let exchange = try await Self.runOwnedService(worker, job: job, context: context,
                deadline: deadline, relay: relay)
            await relay.drain()
            let completion = try await confirmCompletion(worker, challenge: challenge)
            completionConfirmed = true
            guard completion.disposition == .completed, completion.processExitCode == 0 else {
                throw WindowsServicingError.invalidOutput
            }
            try WindowsServicingEncoding.check(deadline)
            let receipt = try decode(WindowsServicingWorkerResult.self, envelope: exchange.result)
            try validate(receipt, context: context, job: job)
            try await job.reverify(deadline: deadline)
            try await verifyReturnedFiles(exchange, receipt: receipt, job: job, deadline: deadline)
            try await validateSelection(job.manifest.scope)
            try WindowsServicingEncoding.check(deadline)
            guard let key else { throw WindowsServicingError.invalidWorkerEvidence }
            return .init(outputWIM: exchange.outputWIM, receipt: receipt, manifest: job.manifest,
                workerResultEnvelope: exchange.result, workerPublicKeySHA256: key.fingerprint, logs: exchange.logs,
                workerContextEnvelope: envelope)
        } catch {
            if dispatched && !completionConfirmed {
                // Also request rollback after ordinary failure or lost contact.
                // This request is not a physical-exit acknowledgment.
                relay.request()
                await relay.drain()
                do {
                    _ = try await confirmCompletion(worker, challenge: challenge)
                    completionConfirmed = true
                } catch {
                    active?.requiresReconciliation = true
                    throw WindowsServicingError.invalidWorkerEvidence
                }
            }
            throw error
        }
    }

    /// Explicit recovery can free an unresolved admission only from a fresh,
    /// authenticated physical completion for the exact retained challenge.
    public func reconcile() async throws {
        guard let retained = active, let worker else { return }
        guard retained.requiresReconciliation else { throw WindowsServicingError.busy }
        _ = try await confirmCompletion(worker, challenge: retained.challenge)
        if active?.challenge == retained.challenge { active = nil }
    }

    /// Reconstructs only a blocked cleanup admission from a private durable
    /// receipt. It cannot produce a result or authorize a new service request.
    public func restoreUnresolved(_ challenge: WindowsServicingWorkerChallenge) throws {
        guard active == nil else { throw WindowsServicingError.busy }
        guard worker != nil, key != nil, !approvedStacks.isEmpty,
              challenge.jobID != PXECoreContractIdentifiers.zeroUUID,
              challenge.nonce != PXECoreContractIdentifiers.zeroUUID,
              WindowsServicingEncoding.isDigest(challenge.manifestSHA256) else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        active = Active(challenge: challenge, requiresReconciliation: true)
    }

    private static func runOwnedService(
        _ worker: any WindowsServicingWorkerAdapting, job: PreparedWindowsServicingJob,
        context: WindowsServicingWorkerContext, deadline: Date, relay: WindowsServicingCancellationRelay
    ) async throws -> WindowsServicingWorkerExchange {
        let physical = Task { try await worker.service(job, context: context) }
        let watchdog = Task {
            do {
                try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
                relay.request(); physical.cancel()
            } catch { /* Cancelled because the owned service call returned. */ }
        }
        do {
            let result = try await withTaskCancellationHandler {
                try await physical.value
            } onCancel: { relay.request(); physical.cancel() }
            watchdog.cancel(); await watchdog.value
            return result
        } catch {
            watchdog.cancel(); await watchdog.value
            if Date() >= deadline { throw WindowsServicingError.deadlineExceeded }
            throw error
        }
        // No race returns early: even a noncooperative provider remains owned
        // until its actual call returns, followed by authenticated cleanup.
    }

    private func confirmCompletion(
        _ worker: any WindowsServicingWorkerAdapting, challenge: WindowsServicingWorkerChallenge
    ) async throws -> WindowsServicingPhysicalCompletion {
        // The cleanup call must survive cancellation of the operator request.
        // Its owned task is awaited; no timer releases a still-running worker.
        let task = Task { try await worker.physicalCompletion(challenge) }
        let envelope = try await task.value
        let completion = try decode(WindowsServicingPhysicalCompletion.self, envelope: envelope)
        guard completion.challenge == challenge, completion.activeMountCount == 0 else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        guard let key else { throw WindowsServicingError.invalidWorkerEvidence }
        if verifiedCompletions.count >= 64 { verifiedCompletions.removeAll() }
        verifiedCompletions[challenge.jobID] = VerifiedWindowsServicingPhysicalCompletion(
            completion: completion, workerPublicKeySHA256: key.fingerprint)
        return completion
    }

    private func decode<T: Codable>(_ type: T.Type, envelope: WindowsServicingSignedEnvelope) throws -> T {
        guard let key, envelope.payload.count <= 256 * 1_024,
              key.verify(envelope.signature, payload: envelope.payload) else { throw WindowsServicingError.invalidWorkerEvidence }
        let value = try JSONDecoder().decode(type, from: envelope.payload)
        guard try WindowsServicingEncoding.data(value) == envelope.payload else { throw WindowsServicingError.invalidWorkerEvidence }
        return value
    }

    private func validate(_ receipt: WindowsServicingWorkerResult, context: WindowsServicingWorkerContext, job: PreparedWindowsServicingJob) throws {
        try Self.validateReceiptShape(receipt, context: context, manifest: job.manifest, requireFresh: true)
    }
    static func validateReceiptShape(_ receipt: WindowsServicingWorkerResult, context: WindowsServicingWorkerContext,
                                    manifest: WindowsServicingManifest, requireFresh: Bool) throws {
        let now = Int64(Date().timeIntervalSince1970)
        let expectedIDs = Set(manifest.packages.map(\.id))
        guard receipt.challenge == context.challenge,
              !requireFresh || context.expiresAt > now,
              receipt.contextSHA256 == (try WindowsServicingEncoding.digest(context)),
              receipt.inputSHA256Before == manifest.input.sha256,
              receipt.inputSHA256After == manifest.input.sha256,
              receipt.target == manifest.target,
              receipt.output.relativePath == "derived.wim",
              (1...WindowsServicingPreparation.maximumWIMBytes).contains(receipt.output.byteCount),
              WindowsServicingEncoding.isDigest(receipt.output.sha256), receipt.output.sha256 != manifest.input.sha256,
              receipt.signers.count == expectedIDs.count, Set(receipt.signers.map(\.packageID)) == expectedIDs,
              receipt.installedDrivers.count == expectedIDs.count, Set(receipt.installedDrivers.map(\.packageID)) == expectedIDs,
              Set(receipt.installedDrivers.map { $0.publishedINF.lowercased() }).count == expectedIDs.count,
              receipt.logs.count == 2, Set(receipt.logs.map(\.relativePath)) == ["dism.log", "driver-verification.json"] else {
            throw WindowsServicingError.invalidOutput
        }
        for package in manifest.packages {
            guard let signer = receipt.signers.first(where: { $0.packageID == package.id }),
                  signer.status == .verified, signer.closureSHA256 == package.closureSHA256,
                  signer.verificationPolicy == "kernel-mode-catalog-membership-target-os-v1",
                  signer.catalogSHA256 == package.catalog.sha256, signer.target == manifest.target,
                  WindowsServicingEncoding.isDigest(signer.signerCertificateSHA256),
                  WindowsServicingEncoding.isDigest(signer.rootCertificateSHA256),
                  signer.revocationCheckedAt >= 0, signer.revocationCheckedAt <= 253_402_300_799,
                  signer.validUntil > signer.revocationCheckedAt, signer.validUntil <= 253_402_300_799,
                  !requireFresh || (signer.revocationCheckedAt >= now - 3_600 && signer.revocationCheckedAt <= now + 60 && signer.validUntil > now),
                  let installed = receipt.installedDrivers.first(where: { $0.packageID == package.id }),
                  installed.closureSHA256 == package.closureSHA256, installed.target == manifest.target,
                  installed.publishedINF.lowercased().hasPrefix("oem"),
                  installed.publishedINF.lowercased().hasSuffix(".inf"),
                  !installed.publishedINF.contains("/"), !installed.publishedINF.contains("\\"),
                  installed.hardwareIDs.count <= 256,
                  Set(installed.hardwareIDs.map { $0.uppercased() }).count == installed.hardwareIDs.count,
                  Set(installed.hardwareIDs.map { $0.uppercased() })
                    == Set(package.hardwareIDs).intersection(manifest.scope.target.hardwareIDs.map { $0.uppercased() }) else {
                throw WindowsServicingError.invalidOutput
            }
        }
    }

    private func verifyReturnedFiles(
        _ exchange: WindowsServicingWorkerExchange, receipt: WindowsServicingWorkerResult,
        job: PreparedWindowsServicingJob, deadline: Date
    ) async throws {
        let inputSeal = try ReadOnlyISODescriptorVerifier.seal(descriptor: job.inputWIM.fileDescriptor, failureMessage: "The original WIM changed.")
        let outputSeal = try ReadOnlyISODescriptorVerifier.seal(descriptor: exchange.outputWIM.fileDescriptor, failureMessage: "Derived WIM is missing.")
        guard inputSeal.device != outputSeal.device || inputSeal.inode != outputSeal.inode else { throw WindowsServicingError.invalidOutput }
        for original in job.driverFiles.values {
            let seal = try ReadOnlyISODescriptorVerifier.seal(descriptor: original.fileDescriptor, failureMessage: "An original driver file changed.")
            guard seal.device != outputSeal.device || seal.inode != outputSeal.inode else { throw WindowsServicingError.invalidOutput }
        }
        _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: exchange.outputWIM.fileDescriptor,
            expectedByteCount: receipt.output.byteCount, expectedSHA256: receipt.output.sha256, label: "derived worker WIM")
        try WindowsServicingEncoding.check(deadline)
        let output = try WindowsWIMInspector.inspect(fileHandle: exchange.outputWIM)
        guard let entry = output.entries.first(where: { $0.index == job.manifest.target.index }),
              entry.architecture == job.manifest.target.architecture,
              entry.versionMajor == 10, entry.versionMinor == 0,
              entry.build == job.manifest.target.build, entry.servicingBuild == job.manifest.target.servicingBuild,
              entry.editionID == job.manifest.target.edition, entry.name == job.manifest.target.imageName,
              entry.installationType == job.manifest.target.installationType,
              Set(exchange.logs.keys) == Set(receipt.logs.map(\.relativePath)) else { throw WindowsServicingError.invalidOutput }
        for file in receipt.logs {
            guard let handle = exchange.logs[file.relativePath], (1...16 * 1_024 * 1_024).contains(file.byteCount),
                  WindowsServicingEncoding.isDigest(file.sha256) else { throw WindowsServicingError.invalidOutput }
            _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: handle.fileDescriptor,
                expectedByteCount: file.byteCount, expectedSHA256: file.sha256, label: "worker evidence")
            try WindowsServicingEncoding.check(deadline)
        }
    }
}

/// The Windows adapter uses a provisioned nonexportable CNG RSA-3072 key.
/// Exact key bytes and algorithm are enrolled independently of peer messages.
final class WindowsServicingWorkerVerificationKey: @unchecked Sendable {
    let fingerprint: String
    private let ed25519: Curve25519.Signing.PublicKey?
    private let rsa: SecKey?
    init(data: Data, algorithm: WindowsServicingWorkerSignatureAlgorithm) throws {
        fingerprint = WindowsServicingEncoding.sha256(data)
        switch algorithm {
        case .ed25519:
            ed25519 = try Curve25519.Signing.PublicKey(rawRepresentation: data); rsa = nil
        case .rsaPSSSHA2563072:
            let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA,
                kSecAttrKeyClass: kSecAttrKeyClassPublic, kSecAttrKeySizeInBits: 3_072]
            guard let key = SecKeyCreateWithData(data as CFData, attributes as CFDictionary, nil),
                  let actual = SecKeyCopyAttributes(key) as? [CFString: Any],
                  (actual[kSecAttrKeySizeInBits] as? NSNumber)?.intValue == 3_072,
                  SecKeyIsAlgorithmSupported(key, .verify, .rsaSignatureMessagePSSSHA256) else {
                throw WindowsServicingError.invalidWorkerEvidence
            }
            ed25519 = nil; rsa = key
        }
    }
    func verify(_ signature: Data, payload: Data) -> Bool {
        if let ed25519 { return signature.count == 64 && ed25519.isValidSignature(signature, for: payload) }
        guard let rsa, signature.count == 384 else { return false }
        return SecKeyVerifySignature(rsa, .rsaSignatureMessagePSSSHA256, payload as CFData, signature as CFData, nil)
    }
    func verifiedPhysicalCompletion(_ envelope: WindowsServicingSignedEnvelope,
                                    challenge: WindowsServicingWorkerChallenge) throws -> VerifiedWindowsServicingPhysicalCompletion {
        guard envelope.payload.count <= 256 * 1_024, verify(envelope.signature, payload: envelope.payload) else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        let result = try JSONDecoder().decode(WindowsServicingPhysicalCompletion.self, from: envelope.payload)
        guard result.challenge == challenge, result.activeMountCount == 0,
              try WindowsServicingEncoding.data(result) == envelope.payload else { throw WindowsServicingError.invalidWorkerEvidence }
        return .init(completion: result, workerPublicKeySHA256: fingerprint)
    }
}

private final class WindowsServicingCancellationRelay: @unchecked Sendable {
    private let lock = NSLock()
    private let worker: any WindowsServicingWorkerAdapting
    private let challenge: WindowsServicingWorkerChallenge
    private var task: Task<Void, Never>?
    init(worker: any WindowsServicingWorkerAdapting, challenge: WindowsServicingWorkerChallenge) {
        self.worker = worker; self.challenge = challenge
    }
    func request() {
        lock.withLock {
            guard task == nil else { return }
            task = Task { await worker.requestCancellation(challenge) }
        }
    }
    func drain() async { let owned = lock.withLock { task }; await owned?.value }
}
