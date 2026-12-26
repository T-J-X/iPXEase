import Darwin
import Foundation
import PXECore

struct WindowsDriverArchiveExchange: Sendable {
    let envelope: WindowsServicingSignedEnvelope
    let directory: FileHandle
    let directoryURL: URL
}
protocol WindowsDriverArchiveWorkerAdapting: Sendable {
    func authenticate(_ challenge: WindowsServicingWorkerChallenge) async throws -> WindowsServicingSignedEnvelope
    func extract(_ source: PreparedWindowsDriverArchive, context: WindowsDriverExtractionContext) async throws -> WindowsDriverArchiveExchange
    func requestCancellation(_ challenge: WindowsServicingWorkerChallenge) async
    func physicalCompletion(_ challenge: WindowsServicingWorkerChallenge) async throws -> WindowsServicingSignedEnvelope
}
struct VerifiedWindowsDriverArchiveResult: Sendable {
    let review: WindowsDriverExtractedSourceReview
    let exchange: WindowsDriverArchiveExchange
    let context: WindowsServicingSignedEnvelope
}

actor WindowsDriverArchiveCoordinator {
    private let worker: any WindowsDriverArchiveWorkerAdapting
    private let key: WindowsServicingWorkerVerificationKey
    private let approvedStacks: Set<WindowsServicingWorkerStack>
    private let tools: WindowsDriverExtractionTools
    private var retained: WindowsServicingWorkerChallenge?
    private var requiresReconciliation = false
    private(set) var verifiedCompletion: VerifiedWindowsServicingPhysicalCompletion?
    var isOccupied: Bool { retained != nil }
    init(worker: any WindowsDriverArchiveWorkerAdapting, publicKey: Data,
         algorithm: WindowsServicingWorkerSignatureAlgorithm, approvedStacks: Set<WindowsServicingWorkerStack>,
         tools: WindowsDriverExtractionTools) throws {
        try tools.validate()
        // Reuse the exact compatibility-row validation, not an invented ADK row.
        _ = try WindowsServicingWorkerCoordinator(enrolledWorkerPublicKey: publicKey,
            signatureAlgorithm: algorithm, approvedStacks: approvedStacks)
        guard !approvedStacks.isEmpty else { throw WindowsServicingError.unsupportedWorker }
        self.worker = worker; key = try .init(data: publicKey, algorithm: algorithm)
        self.approvedStacks = approvedStacks; self.tools = tools
    }
    func extract(_ source: PreparedWindowsDriverArchive, deadline: Date,
                 validateAuthority: @escaping @Sendable () async throws -> Void,
                 didReserve: @escaping @Sendable (WindowsServicingWorkerChallenge) async throws -> Void,
                 didAuthorizeTransfer: @escaping @Sendable () async throws -> Void) async throws -> VerifiedWindowsDriverArchiveResult {
        guard retained == nil else { throw WindowsServicingError.busy }
        let challenge = source.challenge
        retained = challenge; verifiedCompletion = nil
        var dispatched = false; var completed = false
        defer { if !dispatched || completed { retained = nil } }
        let relay = WindowsDriverArchiveCancellationRelay(worker: worker, challenge: challenge)
        do {
            try WindowsServicingEncoding.check(deadline)
            try await validateAuthority(); try await source.reverify()
            try await didReserve(challenge)
            dispatched = true
            let envelope = try await worker.authenticate(challenge)
            let context = try decode(WindowsDriverExtractionContext.self, envelope: envelope, maximum: 256 * 1_024)
            let now = Int64(Date().timeIntervalSince1970)
            guard context.challenge == challenge, approvedStacks.contains(context.stack),
                  context.extractionTools == tools, context.expiresAt > now,
                  context.expiresAt <= now + 3_600 else { throw WindowsServicingError.unsupportedWorker }
            try WindowsServicingEncoding.check(deadline)
            try await validateAuthority(); try await source.reverify(); try await didAuthorizeTransfer()
            let physical = Task { try await worker.extract(source, context: context) }
            let watchdog = Task {
                do {
                    try await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
                    relay.request(); physical.cancel()
                } catch { }
            }
            let exchange: WindowsDriverArchiveExchange
            do {
                exchange = try await withTaskCancellationHandler { try await physical.value } onCancel: {
                    relay.request(); physical.cancel()
                }
                watchdog.cancel(); await watchdog.value
            } catch {
                watchdog.cancel(); await watchdog.value
                if Date() >= deadline { throw WindowsServicingError.deadlineExceeded }
                throw error
            }
            await relay.drain()
            let completion = try await confirmCompletion(challenge)
            completed = true
            guard completion.disposition == .completed, completion.processExitCode == 0 else {
                try? exchange.directory.close(); throw WindowsServicingError.invalidOutput
            }
            var accepted = false; defer { if !accepted { try? exchange.directory.close() } }
            let result = try decode(WindowsDriverArchiveExtractionResult.self, envelope: exchange.envelope,
                maximum: WindowsDriverArchiveEvidence.maximumPayloadBytes)
            try WindowsDriverArchiveEvidence.validate(result, context: context, request: source.request)
            try await validateAuthority(); try await source.reverify()
            for file in result.files {
                try WindowsServicingEncoding.check(deadline)
                let handle = try Self.openMember(file.relativePath, directory: exchange.directory)
                defer { try? handle.close() }
                _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: handle.fileDescriptor,
                    expectedByteCount: file.byteCount, expectedSHA256: file.sha256, label: "extracted driver source")
            }
            try await validateAuthority(); try await source.reverify()
            try WindowsServicingEncoding.check(deadline)
            accepted = true
            return .init(review: .init(id: source.request.jobID, request: source.request, result: result,
                receiptSHA256: WindowsServicingEncoding.sha256(exchange.envelope.payload), workerPublicKeySHA256: key.fingerprint),
                exchange: exchange, context: envelope)
        } catch {
            if dispatched && !completed {
                relay.request(); await relay.drain()
                do { _ = try await confirmCompletion(challenge); completed = true }
                catch { requiresReconciliation = true; throw WindowsServicingError.invalidWorkerEvidence }
            }
            throw error
        }
    }
    func restoreUnresolved(_ challenge: WindowsServicingWorkerChallenge) throws {
        guard retained == nil, challenge.jobID != PXECoreContractIdentifiers.zeroUUID,
              challenge.nonce != PXECoreContractIdentifiers.zeroUUID,
              WindowsServicingEncoding.isDigest(challenge.manifestSHA256) else { throw WindowsServicingError.invalidWorkerEvidence }
        retained = challenge; requiresReconciliation = true
    }
    func reconcile() async throws {
        guard let retained, requiresReconciliation else { throw WindowsServicingError.invalidSelection }
        _ = try await confirmCompletion(retained)
        self.retained = nil; requiresReconciliation = false
    }
    private func confirmCompletion(_ challenge: WindowsServicingWorkerChallenge) async throws -> WindowsServicingPhysicalCompletion {
        let task = Task { try await worker.physicalCompletion(challenge) }
        let envelope = try await task.value
        let token = try key.verifiedPhysicalCompletion(envelope, challenge: challenge)
        verifiedCompletion = token
        return token.completion
    }
    private func decode<T: Codable>(_ type: T.Type, envelope: WindowsServicingSignedEnvelope, maximum: Int) throws -> T {
        guard envelope.payload.count <= maximum, key.verify(envelope.signature, payload: envelope.payload) else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        let result = try JSONDecoder().decode(type, from: envelope.payload)
        guard try WindowsServicingEncoding.data(result) == envelope.payload else { throw WindowsServicingError.invalidWorkerEvidence }
        return result
    }
    static func openMember(_ path: String, directory: FileHandle) throws -> FileHandle {
        try WindowsDriverArchiveEvidence.validatePath(path)
        var parent = fcntl(directory.fileDescriptor, F_DUPFD_CLOEXEC, 0)
        guard parent >= 0 else { throw WindowsServicingError.unsafeSource }
        defer { if parent >= 0 { close(parent) } }
        let parts = path.split(separator: "/").map(String.init)
        for (index, part) in parts.enumerated() {
            let descriptor = openat(parent, part, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC |
                (index < parts.count - 1 ? O_DIRECTORY : 0))
            guard descriptor >= 0 else { throw WindowsServicingError.unsafeSource }
            close(parent); parent = descriptor
        }
        let seal = try ReadOnlyISODescriptorVerifier.seal(descriptor: parent, failureMessage: "An extracted member is not regular.")
        guard seal.ownerUserID == geteuid(), seal.linkCount == 1, seal.mode & 0o022 == 0 else { throw WindowsServicingError.unsafeSource }
        let result = parent; parent = -1
        return FileHandle(fileDescriptor: result, closeOnDealloc: true)
    }
}

private final class WindowsDriverArchiveCancellationRelay: @unchecked Sendable {
    private let lock = NSLock()
    private let worker: any WindowsDriverArchiveWorkerAdapting
    private let challenge: WindowsServicingWorkerChallenge
    private var physical: Task<Void, Never>?
    init(worker: any WindowsDriverArchiveWorkerAdapting, challenge: WindowsServicingWorkerChallenge) {
        self.worker = worker; self.challenge = challenge
    }
    func request() {
        lock.withLock {
            if physical == nil { physical = Task { await worker.requestCancellation(challenge) } }
        }
    }
    func drain() async { let task = lock.withLock { physical }; await task?.value }
}

/// Keeps an operator cancellation effective during local retained copies after
/// the remote provider returned. It never releases physical worker admission.
final class WindowsWorkerLocalCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var requested = false
    func request() { lock.withLock { requested = true } }
    func check() throws {
        if lock.withLock({ requested }) { throw CancellationError() }
        try Task.checkCancellation()
    }
}
