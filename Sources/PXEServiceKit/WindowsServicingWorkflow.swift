import CryptoKit
import Darwin
import Foundation
import PXECore

public struct WindowsServicingEnrollmentRequest: Sendable {
    public let hostAlias: String
    public let knownHostsFileURL: URL
    public let knownHostsSHA256: String
    public let publicKeyFileURL: URL
    public let publicKeySHA256: String
    public let signatureAlgorithm: WindowsServicingWorkerSignatureAlgorithm
    public let compatibilityPolicyFileURL: URL
    public let compatibilityPolicySHA256: String
    public init(hostAlias: String, knownHostsFileURL: URL, knownHostsSHA256: String,
                publicKeyFileURL: URL, publicKeySHA256: String, signatureAlgorithm: WindowsServicingWorkerSignatureAlgorithm,
                compatibilityPolicyFileURL: URL, compatibilityPolicySHA256: String) {
        self.hostAlias = hostAlias; self.knownHostsFileURL = knownHostsFileURL; self.knownHostsSHA256 = knownHostsSHA256
        self.publicKeyFileURL = publicKeyFileURL; self.publicKeySHA256 = publicKeySHA256; self.signatureAlgorithm = signatureAlgorithm
        self.compatibilityPolicyFileURL = compatibilityPolicyFileURL; self.compatibilityPolicySHA256 = compatibilityPolicySHA256
    }
}
public struct WindowsServicingPreparationRequest: Sendable {
    public let imageID: UUID
    public let profileID: UUID
    public let expectedCatalogRevision: UInt64
    public let imageIndex: Int
    public let hardwareInventoryURL: URL
    public let hardwareInventorySHA256: String
    public init(imageID: UUID, profileID: UUID, expectedCatalogRevision: UInt64, imageIndex: Int,
                hardwareInventoryURL: URL, hardwareInventorySHA256: String) {
        self.imageID = imageID; self.profileID = profileID; self.expectedCatalogRevision = expectedCatalogRevision
        self.imageIndex = imageIndex; self.hardwareInventoryURL = hardwareInventoryURL
        self.hardwareInventorySHA256 = hardwareInventorySHA256
    }
}
public struct WindowsServicingCompatibilityPolicy: Codable, Hashable, Sendable {
    public var schemaVersion: Int
    public var approvedStacks: [WindowsServicingWorkerStack]
    public var extractionTools: WindowsDriverExtractionTools? = nil
}
public struct WindowsServicingEnrollmentSummary: Codable, Sendable {
    public let hostAlias: String
    public let publicKeySHA256: String
    public let knownHostsSHA256: String
    public let compatibilityPolicySHA256: String
    public let signatureAlgorithm: WindowsServicingWorkerSignatureAlgorithm
}
public struct WindowsServicingPlanReview: Sendable {
    public let id: UUID
    public let manifest: WindowsServicingManifest
    public let manifestSHA256: String
    public let hardwareEvidenceIsImported: Bool = true
    public let profileRevision: UInt64
    public let imageSHA256: String
}
public struct WindowsServicingCandidateReview: Codable, Sendable, Identifiable {
    public let id: UUID
    public let manifest: WindowsServicingManifest
    public let receipt: WindowsServicingWorkerResult
    public let output: WindowsServicingFile
    public let receiptSHA256: String
    public let workerPublicKeySHA256: String
    public let workerResultPayload: Data
    public let workerResultSignature: Data
    public let workerContextPayload: Data
    public let workerContextSignature: Data
    public var requiresRequalification: Bool { true }
}
public enum WindowsWorkerOperationKind: String, Codable, Sendable { case windowsServicing, driverArchiveExtraction }

public struct WindowsServicingOperationReview: Codable, Sendable {
    public enum Phase: String, Codable, Sendable { case preparing, servicing, cancelling, cleanupRequired, completed, failed }
    public let jobID: UUID
    public var phase: Phase
    public var challenge: WindowsServicingWorkerChallenge?
    public let manifestSHA256: String
    public var message: String?
    public var localCleanupPending: Bool? = nil
    public var transferAdmitted: Bool? = nil
    public var kind: WindowsWorkerOperationKind? = nil
}
public struct WindowsServicingWorkflowStatus: Sendable {
    public let enrollment: WindowsServicingEnrollmentSummary?
    public let operation: WindowsServicingOperationReview?
    public let candidates: [WindowsServicingCandidateReview]
    public let isBusy: Bool
    public let isVerificationRepairAllowed: Bool
    public var extractedSources: [WindowsDriverExtractedSourceReview] = []
}

/// Ordinary unprivileged operator workflow. It uses the current ManagedLibrary
/// and a separate private journal; servicing never aliases an ISO import or
/// grants catalog Ready, profile enablement, publication or server startup.
public actor WindowsServicingWorkflow {
    private struct Enrollment: Codable, Sendable {
        let summary: WindowsServicingEnrollmentSummary
        let publicKey: Data
        let knownHosts: Data
        let policy: WindowsServicingCompatibilityPolicy
        let policyData: Data
    }
    private struct RetainedPlan: Sendable {
        let job: PreparedWindowsServicingJob
        let authority: ManagedWindowsServicingAuthority
    }
    private let library: ManagedLibrary
    private let store: WindowsServicingPrivateStore
    private let runner: any CommandRunningWithStandardInput
    private var enrollment: Enrollment?
    private var adapter: SSHWindowsServicingWorkerAdapter?
    private var coordinator: WindowsServicingWorkerCoordinator?
    private var plans: [UUID: RetainedPlan] = [:]
    private var operation: WindowsServicingOperationReview?
    private var candidates: [WindowsServicingCandidateReview] = []
    private var physical: Task<WindowsServicingDerivedCandidate, any Error>?
    private var mutation = false
    private let extractedStore: WindowsDriverExtractedSourceStore
    private var extractedSources: [StoredWindowsDriverExtractedSource] = []
    private var archivePlans: [UUID: PreparedWindowsDriverArchive] = [:]
    private var archiveAdapter: SSHWindowsDriverArchiveExtractionAdapter?
    private var archiveCoordinator: WindowsDriverArchiveCoordinator?
    private var archivePhysical: Task<VerifiedWindowsDriverArchiveResult, any Error>?
    private var localCancellation: WindowsWorkerLocalCancellation?

    public init(library: ManagedLibrary, root: URL,
                runner: any CommandRunningWithStandardInput = FoundationCommandRunner(maximumCapturedBytes: 6 * 1_024 * 1_024 + 1)) throws {
        self.library = library; self.runner = runner; store = try WindowsServicingPrivateStore(root: root)
        extractedStore = try WindowsDriverExtractedSourceStore(root: store.root.appendingPathComponent("ExtractedSources", isDirectory: true))
        extractedSources = try extractedStore.reviews()
        enrollment = try store.read(Enrollment.self, name: "enrollment.json")
        operation = try store.read(WindowsServicingOperationReview.self, name: "operation.json")
        // A directory commit can precede index commit. Recover its private
        // receipt as an unqualified review, never as catalog Ready.
        candidates = try store.candidateReceipts()
        guard candidates.count <= 64, Set(candidates.map(\.id)).count == candidates.count else { throw WindowsServicingError.invalidOutput }
        if let enrolled = enrollment {
            let pair = try Self.makeTransport(enrolled, store: store, runner: runner)
            adapter = pair.0; coordinator = pair.1
            let archivePair = try Self.makeArchiveTransport(enrolled, store: store, runner: runner)
            archiveAdapter = archivePair?.0; archiveCoordinator = archivePair?.1
            for source in extractedSources where source.review.workerPublicKeySHA256 == enrolled.summary.publicKeySHA256 {
                try Self.validateExtractedReceipt(source, enrollment: enrolled)
            }
            for candidate in candidates where candidate.workerPublicKeySHA256 == enrolled.summary.publicKeySHA256 {
                try Self.validateCandidateReceipt(candidate, enrollment: enrolled)
            }
        }
        if let current = operation, [.preparing, .servicing, .cancelling].contains(current.phase) || current.localCleanupPending == true {
            operation?.phase = .cleanupRequired
            operation?.message = "Preparation was interrupted. Confirm the retained worker's process and mount cleanup before continuing."
            try store.write(operation, name: "operation.json")
        }
    }

    public func status() throws -> WindowsServicingWorkflowStatus {
        if physical != nil || archivePhysical != nil { operation = try store.read(WindowsServicingOperationReview.self, name: "operation.json") ?? operation }
        return .init(enrollment: enrollment?.summary, operation: operation, candidates: candidates,
              isBusy: mutation || physical != nil || archivePhysical != nil || operation?.phase == .cleanupRequired,
              isVerificationRepairAllowed: !mutation && physical == nil && archivePhysical == nil && operation?.phase == .cleanupRequired && operation?.transferAdmitted != true,
              extractedSources: extractedSources.map(\.review))
    }

    public func enroll(_ request: WindowsServicingEnrollmentRequest,
                       validateAuthority: @Sendable () async throws -> Void = {}) async throws {
        let repairing = !mutation && physical == nil && archivePhysical == nil && operation?.phase == .cleanupRequired && operation?.transferAdmitted != true
        if repairing {
            guard let enrollment, request.hostAlias == enrollment.summary.hostAlias,
                  request.knownHostsSHA256 == enrollment.summary.knownHostsSHA256 else { throw WindowsServicingError.invalidSelection }
        } else { try requireIdle() }
        mutation = true; defer { mutation = false }
        try await validateAuthority()
        let pin = try Self.reviewedFile(request.knownHostsFileURL, hash: request.knownHostsSHA256, maximum: 128 * 1_024)
        let key = try Self.reviewedFile(request.publicKeyFileURL, hash: request.publicKeySHA256, maximum: 2_048)
        let policyData = try Self.reviewedFile(request.compatibilityPolicyFileURL, hash: request.compatibilityPolicySHA256, maximum: 128 * 1_024)
        let policy = try JSONDecoder().decode(WindowsServicingCompatibilityPolicy.self, from: policyData)
        guard policy.schemaVersion == 1, !policy.approvedStacks.isEmpty,
              Set(policy.approvedStacks).count == policy.approvedStacks.count else { throw WindowsServicingError.unsupportedWorker }
        let value = Enrollment(summary: .init(hostAlias: request.hostAlias, publicKeySHA256: request.publicKeySHA256,
            knownHostsSHA256: request.knownHostsSHA256, compatibilityPolicySHA256: request.compatibilityPolicySHA256,
            signatureAlgorithm: request.signatureAlgorithm), publicKey: key, knownHosts: pin, policy: policy, policyData: policyData)
        try await validateAuthority()
        let pair = try Self.makeTransport(value, store: store, runner: runner)
        let archivePair = try Self.makeArchiveTransport(value, store: store, runner: runner)
        if repairing && operation?.kind == .driverArchiveExtraction && archivePair == nil { throw WindowsServicingError.unsupportedWorker }
        try Task.checkCancellation()
        try store.write(value, name: "enrollment.json")
        enrollment = value; adapter = pair.0; coordinator = pair.1; plans.removeAll(); archivePlans.removeAll()
        archiveAdapter = archivePair?.0; archiveCoordinator = archivePair?.1
    }

    public func prepare(_ request: WindowsServicingPreparationRequest,
                        validateAuthority: @Sendable () async throws -> Void = {}) async throws -> WindowsServicingPlanReview {
        try requireIdle(); guard enrollment != nil else { throw WindowsServicingError.workerUnavailable }
        mutation = true; defer { mutation = false }
        try await validateAuthority()
        let authority = try await ManagedWindowsServicingAuthority.capture(library: library, request: request)
        let job = try await authority.prepare(deadline: Date().addingTimeInterval(600))
        try await authority.validate(job.manifest.scope)
        try await validateAuthority()
        // An unsaved plan never owns a remote process; it is intentionally
        // discarded on restart and must be freshly prepared from source facts.
        plans.removeAll(); plans[job.manifest.jobID] = RetainedPlan(job: job, authority: authority)
        return .init(id: job.manifest.jobID, manifest: job.manifest, manifestSHA256: job.manifestSHA256,
            profileRevision: authority.profileRevision, imageSHA256: authority.imageSHA256)
    }

    public func start(planID: UUID, expectedManifestSHA256: String,
                      validateAuthority: @escaping @Sendable () async throws -> Void = {}) async throws -> WindowsServicingCandidateReview {
        try requireIdle()
        guard let retained = plans.removeValue(forKey: planID), retained.job.manifestSHA256 == expectedManifestSHA256,
              let coordinator else { throw WindowsServicingError.invalidSelection }
        mutation = true
        let localCancellation = WindowsWorkerLocalCancellation()
        self.localCancellation = localCancellation
        defer { self.localCancellation = nil }
        do { try await validateAuthority() } catch { mutation = false; throw error }
        do { try localCancellation.check() } catch { mutation = false; throw error }
        operation = .init(jobID: planID, phase: .preparing, manifestSHA256: expectedManifestSHA256)
        do { try store.write(operation, name: "operation.json") } catch { mutation = false; throw error }
        let store = self.store
        let task = Task {
            try await coordinator.service(retained.job, deadline: Date().addingTimeInterval(1_800),
                validateSelection: { try localCancellation.check(); try await validateAuthority(); try await retained.authority.validate($0) },
                didReserve: { challenge in
                    try store.write(WindowsServicingOperationReview(jobID: planID, phase: .servicing,
                        challenge: challenge, manifestSHA256: expectedManifestSHA256), name: "operation.json")
                }, didAuthorizeTransfer: {
                    var record = try store.read(WindowsServicingOperationReview.self, name: "operation.json")
                    guard record?.jobID == planID, record?.manifestSHA256 == expectedManifestSHA256 else {
                        throw WindowsServicingError.invalidWorkerEvidence
                    }
                    record?.transferAdmitted = true; try store.write(record, name: "operation.json")
                })
        }
        physical = task
        let authorityMonitor = Task {
            do {
                while true {
                    try Task.checkCancellation()
                    try await validateAuthority()
                    try await Task.sleep(for: .seconds(1))
                }
            } catch is CancellationError { /* Joined when the physical call ends. */ }
            catch { task.cancel() }
        }
        defer { physical = nil; mutation = false }
        do {
            let result = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            authorityMonitor.cancel(); await authorityMonitor.value
            try await validateAuthority()
            try await retained.authority.verifyOriginalAfterService()
            operation = try store.read(WindowsServicingOperationReview.self, name: "operation.json") ?? operation
            operation?.localCleanupPending = true
            try store.write(operation, name: "operation.json")
            guard candidates.count < 64 else { throw WindowsServicingError.invalidOutput }
            let candidate = try await persist(result, interruptionCheck: { try localCancellation.check() })
            try await validateAuthority()
            try await retained.authority.validate(retained.job.manifest.scope)
            try localCancellation.check()
            try Task.checkCancellation()
            candidates.append(candidate); try store.write(candidates, name: "candidates.json")
            operation = try store.read(WindowsServicingOperationReview.self, name: "operation.json")
            operation?.phase = .completed; operation?.message = "Derived Windows image created. Review and requalify it before boot use."
            try store.write(operation, name: "operation.json")
            if let completion = await coordinator.verifiedCompletion(jobID: planID), let adapter {
                try await adapter.discardLocalStaging(jobID: planID, verifiedCompletion: completion)
            }
            operation?.localCleanupPending = false
            try store.write(operation, name: "operation.json")
            return candidate
        } catch {
            authorityMonitor.cancel(); await authorityMonitor.value
            operation = try store.read(WindowsServicingOperationReview.self, name: "operation.json") ?? operation
            if let completion = await coordinator.verifiedCompletion(jobID: planID), let adapter {
                do {
                    try await adapter.discardLocalStaging(jobID: planID, verifiedCompletion: completion)
                    operation?.localCleanupPending = false
                } catch { operation?.localCleanupPending = true }
            }
            do {
                try store.cleanupPendingCandidateStage(jobID: planID, expectedManifestSHA256: expectedManifestSHA256)
            } catch { operation?.localCleanupPending = true }
            operation?.phase = await coordinator.isOccupied || operation?.localCleanupPending == true ? .cleanupRequired : .failed
            operation?.message = operation?.phase == .cleanupRequired
                ? "Worker or owned staging cleanup needs confirmation. Reconcile the retained job before continuing."
                : "Windows preparation did not produce a newly accepted derived image. Original media and profile settings are preserved."
            try store.write(operation, name: "operation.json")
            throw error
        }
    }

    public func cancel() async {
        localCancellation?.request()
        if let archivePhysical {
            operation = (try? store.read(WindowsServicingOperationReview.self, name: "operation.json")) ?? operation
            operation?.phase = .cancelling; operation?.message = "Cancelling extraction; waiting for actual worker cleanup."
            try? store.write(operation, name: "operation.json")
            archivePhysical.cancel(); return
        }
        guard let physical else { return }
        operation = (try? store.read(WindowsServicingOperationReview.self, name: "operation.json")) ?? operation
        operation?.phase = .cancelling; operation?.message = "Cancelling; waiting for worker process exit and mount cleanup."
        try? store.write(operation, name: "operation.json")
        physical.cancel()
    }

    public func reconcile() async throws {
        if operation?.kind == .driverArchiveExtraction { try await reconcileArchive(); return }
        guard !mutation, physical == nil, operation?.phase == .cleanupRequired,
              let coordinator, let adapter else { throw WindowsServicingError.invalidSelection }
        mutation = true; defer { mutation = false }
        guard let challenge = operation?.challenge else {
            operation?.phase = .failed; operation?.message = "No worker request was dispatched. Prepare a fresh plan to retry."
            try store.write(operation, name: "operation.json"); return
        }
        try await adapter.restoreRetained(challenge)
        if !(await coordinator.isOccupied) { try await coordinator.restoreUnresolved(challenge) }
        try await coordinator.reconcile()
        if let completion = await coordinator.verifiedCompletion(jobID: challenge.jobID) {
            try await adapter.discardLocalStaging(jobID: challenge.jobID, verifiedCompletion: completion)
        }
        try store.cleanupPendingCandidateStage(jobID: challenge.jobID, expectedManifestSHA256: challenge.manifestSHA256)
        operation?.localCleanupPending = false
        operation?.phase = .failed; operation?.message = "Worker cleanup is confirmed. Prepare a fresh plan to retry; interrupted output is not admitted."
        try store.write(operation, name: "operation.json")
    }

    public func candidateURL(id: UUID, expectedSHA256: String) async throws -> URL {
        guard let candidate = candidates.first(where: { $0.id == id && $0.output.sha256 == expectedSHA256 }) else { throw WindowsServicingError.invalidSelection }
        try validateCandidateReceipt(candidate)
        return try await verifyCandidateFile(candidate)
    }
    public func prepareCandidateForQualification(id: UUID, expectedOutputSHA256: String,
                                                expectedReceiptSHA256: String,
                                                validateAuthority: @escaping @Sendable () async throws -> Void = {}) async throws -> VerifiedWindowsServicingCandidate {
        try requireIdle()
        mutation = true; defer { mutation = false }
        try await validateAuthority()
        guard let candidate = candidates.first(where: { $0.id == id && $0.output.sha256 == expectedOutputSHA256 &&
            $0.receiptSHA256 == expectedReceiptSHA256 }) else { throw WindowsServicingError.invalidSelection }
        try validateCandidateReceipt(candidate)
        return try await VerifiedWindowsServicingCandidate.capture(review: candidate, library: library, candidateRoot: store.root,
            validateReceipt: { try await validateAuthority(); try await self.revalidateCandidate(candidate) })
    }
    private func revalidateCandidate(_ candidate: WindowsServicingCandidateReview) throws {
        guard candidates.contains(where: { $0.id == candidate.id && $0.receiptSHA256 == candidate.receiptSHA256 &&
            $0.output == candidate.output }) else { throw WindowsServicingError.invalidSelection }
        try validateCandidateReceipt(candidate)
    }
    private func verifyCandidateFile(_ candidate: WindowsServicingCandidateReview) async throws -> URL {
        let id = candidate.id
        let expectedSHA256 = candidate.output.sha256
        let url = store.root.appendingPathComponent("Candidates/\(id.uuidString)/derived.wim")
        let file = try store.openReadOnly(url); defer { try? file.close() }
        _ = try await ReadOnlyISODescriptorVerifier.verify(descriptor: file.fileDescriptor,
            expectedByteCount: candidate.output.byteCount, expectedSHA256: expectedSHA256, label: "unqualified derived candidate")
        return url
    }

    public func discardCandidate(id: UUID, expectedSHA256: String,
                                 validateAuthority: @Sendable () async throws -> Void = {}) async throws {
        try requireIdle()
        mutation = true; defer { mutation = false }
        try await validateAuthority()
        guard let candidate = candidates.first(where: { $0.id == id && $0.output.sha256 == expectedSHA256 }) else {
            throw WindowsServicingError.invalidSelection
        }
        _ = try await verifyCandidateFile(candidate)
        try await validateAuthority()
        try Task.checkCancellation()
        try store.removeCandidate(id: id)
        candidates.removeAll { $0.id == id }; try store.write(candidates, name: "candidates.json")
    }

    public func prepareWindowsDriverArchiveExtraction(_ request: WindowsDriverArchivePreparationRequest,
        validateAuthority: @Sendable () async throws -> Void = {}) async throws -> WindowsDriverArchivePlanReview {
        try requireIdle(); guard archiveCoordinator != nil else { throw WindowsServicingError.workerUnavailable }
        mutation = true; defer { mutation = false }
        try await validateAuthority()
        let prepared = try await PreparedWindowsDriverArchive.prepare(request)
        try await validateAuthority(); try await prepared.reverify()
        plans.removeAll(); archivePlans.removeAll(); archivePlans[prepared.request.jobID] = prepared
        return .init(id: prepared.request.jobID, request: prepared.request, requestSHA256: prepared.requestSHA256,
            sourceFilename: request.sourceURL.lastPathComponent)
    }
    public func startWindowsDriverArchiveExtraction(planID: UUID, expectedRequestSHA256: String,
        validateAuthority: @escaping @Sendable () async throws -> Void = {}) async throws -> WindowsDriverExtractedSourceReview {
        try requireIdle()
        guard let source = archivePlans.removeValue(forKey: planID), source.requestSHA256 == expectedRequestSHA256,
              let archiveCoordinator, let archiveAdapter else { throw WindowsServicingError.invalidSelection }
        mutation = true; defer { mutation = false; archivePhysical = nil }
        let localCancellation = WindowsWorkerLocalCancellation()
        self.localCancellation = localCancellation
        defer { self.localCancellation = nil }
        try await validateAuthority()
        try localCancellation.check()
        operation = .init(jobID: planID, phase: .preparing, manifestSHA256: expectedRequestSHA256, kind: .driverArchiveExtraction)
        try store.write(operation, name: "operation.json")
        let store = self.store
        let physical = Task {
            try await archiveCoordinator.extract(source, deadline: Date().addingTimeInterval(1_800),
                validateAuthority: { try localCancellation.check(); try await validateAuthority() },
                didReserve: { challenge in
                    try store.write(WindowsServicingOperationReview(jobID: planID, phase: .servicing,
                        challenge: challenge, manifestSHA256: expectedRequestSHA256, kind: .driverArchiveExtraction), name: "operation.json")
                }, didAuthorizeTransfer: {
                    var record = try store.read(WindowsServicingOperationReview.self, name: "operation.json")
                    guard record?.jobID == planID, record?.kind == .driverArchiveExtraction,
                          record?.manifestSHA256 == expectedRequestSHA256 else { throw WindowsServicingError.invalidWorkerEvidence }
                    record?.transferAdmitted = true; try store.write(record, name: "operation.json")
                })
        }
        archivePhysical = physical
        let authorityMonitor = Task {
            do {
                while true {
                    try Task.checkCancellation(); try await validateAuthority()
                    try await Task.sleep(for: .seconds(1))
                }
            } catch is CancellationError { }
            catch { physical.cancel() }
        }
        do {
            let result = try await withTaskCancellationHandler { try await physical.value } onCancel: { physical.cancel() }
            defer { try? result.exchange.directory.close() }
            authorityMonitor.cancel(); await authorityMonitor.value
            try await validateAuthority(); try await source.reverify()
            operation = try store.read(WindowsServicingOperationReview.self, name: "operation.json") ?? operation
            operation?.localCleanupPending = true; try store.write(operation, name: "operation.json")
            guard extractedSources.count < 16 else { throw WindowsServicingError.invalidOutput }
            let stored = try await extractedStore.persist(result, interruptionCheck: { try localCancellation.check() })
            try validateExtractedReceipt(stored)
            try await validateAuthority(); try await source.reverify(); try localCancellation.check()
            extractedSources.append(stored)
            guard let completion = await archiveCoordinator.verifiedCompletion else { throw WindowsServicingError.invalidWorkerEvidence }
            try await archiveAdapter.discardLocalStaging(jobID: planID, verifiedCompletion: completion)
            operation?.phase = .completed; operation?.localCleanupPending = false
            operation?.message = "Driver files extracted. Review the inventory and selected package; no trust or boot qualification is granted."
            try store.write(operation, name: "operation.json")
            return stored.review
        } catch {
            authorityMonitor.cancel(); await authorityMonitor.value
            operation = try store.read(WindowsServicingOperationReview.self, name: "operation.json") ?? operation
            if let completion = await archiveCoordinator.verifiedCompletion {
                do {
                    try await archiveAdapter.discardLocalStaging(jobID: planID, verifiedCompletion: completion)
                    operation?.localCleanupPending = false
                } catch { operation?.localCleanupPending = true }
            }
            do { try extractedStore.cleanupPartial(id: planID) }
            catch { operation?.localCleanupPending = true }
            operation?.phase = await archiveCoordinator.isOccupied || operation?.localCleanupPending == true ? .cleanupRequired : .failed
            operation?.message = operation?.phase == .cleanupRequired
                ? "Extraction cleanup needs confirmation. Reconcile this retained job before continuing."
                : "Driver extraction failed. The original archive is preserved."
            try store.write(operation, name: "operation.json"); throw error
        }
    }
    private func reconcileArchive() async throws {
        guard !mutation, physical == nil, archivePhysical == nil, operation?.phase == .cleanupRequired,
              let archiveCoordinator, let archiveAdapter else { throw WindowsServicingError.invalidSelection }
        mutation = true; defer { mutation = false }
        guard let challenge = operation?.challenge else {
            operation?.phase = .failed; operation?.message = "No extraction worker request was dispatched. Review a fresh archive to retry."
            try store.write(operation, name: "operation.json"); return
        }
        try await archiveAdapter.restoreRetained(challenge)
        if !(await archiveCoordinator.isOccupied) { try await archiveCoordinator.restoreUnresolved(challenge) }
        try await archiveCoordinator.reconcile()
        guard let completion = await archiveCoordinator.verifiedCompletion else { throw WindowsServicingError.invalidWorkerEvidence }
        try await archiveAdapter.discardLocalStaging(jobID: challenge.jobID, verifiedCompletion: completion)
        try extractedStore.cleanupPartial(id: challenge.jobID)
        operation?.phase = .failed; operation?.localCleanupPending = false
        operation?.message = "Extraction cleanup is confirmed. Review a fresh source to retry."
        try store.write(operation, name: "operation.json")
    }
    public func adoptExtractedWindowsDriverSource(sourceID: UUID, expectedReceiptSHA256: String,
        validateAuthority: @Sendable () async throws -> Void = {}) async throws -> WindowsDriverSourceRecord {
        try requireIdle(); mutation = true; defer { mutation = false }
        let source = try extractedSource(sourceID, expectedReceiptSHA256: expectedReceiptSHA256)
        try await validateAuthority()
        let inventory = try await extractedStore.verify(source)
        guard !inventory.records.isEmpty, inventory.sourceByteCount > 0 else {
            throw ServiceError.invalidConfiguration("No driver INF was found in this extracted source. Choose a driver archive or review the extraction notes.")
        }
        let record = inventory.reviewRecord(displayHint: "Reviewed \(source.review.request.format.rawValue.uppercased()) archive \(source.review.request.input.sha256.prefix(12))",
            id: sourceID)
        try await validateAuthority(); try Task.checkCancellation()
        let metadata = try await library.catalogMetadataSnapshot()
        if let existing = metadata.windowsDriverSources.first(where: { $0.id == sourceID }) {
            guard existing.sourceSHA256 == record.sourceSHA256, existing.sourceByteCount == record.sourceByteCount,
                  existing.sourceKind == record.sourceKind else { throw WindowsServicingError.invalidSelection }
            return existing
        }
        try await validateAuthority()
        _ = try await library.applyCatalogMetadataMutation(.upsertWindowsDriverSource(record))
        let saved = try await library.catalogMetadataSnapshot()
        guard let result = saved.windowsDriverSources.first(where: { $0.id == sourceID }) else { throw WindowsServicingError.invalidWorkerEvidence }
        return result
    }
    public func prepareExtractedWindowsDriverPackage(sourceID: UUID, expectedReceiptSHA256: String, infRelativePath: String,
        validateAuthority: @Sendable () async throws -> Void = {}) async throws -> URL {
        try requireIdle(); mutation = true; defer { mutation = false }
        let source = try extractedSource(sourceID, expectedReceiptSHA256: expectedReceiptSHA256)
        try await validateAuthority()
        let url = try await extractedStore.prepareFlatPackage(source, infRelativePath: infRelativePath)
        try await validateAuthority(); try Task.checkCancellation()
        try validateExtractedReceipt(source)
        return url
    }
    public func discardExtractedWindowsDriverSource(sourceID: UUID, expectedReceiptSHA256: String,
        validateAuthority: @Sendable () async throws -> Void = {}) async throws {
        try requireIdle(); mutation = true; defer { mutation = false }
        guard let source = extractedSources.first(where: { $0.review.id == sourceID &&
            $0.review.receiptSHA256 == expectedReceiptSHA256 }) else { throw WindowsServicingError.invalidSelection }
        // Ownership and recorded file hashes permit removal even if the worker
        // key was subsequently changed; deletion grants no trust or publication.
        try await validateAuthority(); _ = try await extractedStore.verify(source)
        try await validateAuthority(); try Task.checkCancellation()
        try extractedStore.discard(source)
        extractedSources.removeAll { $0.review.id == sourceID }
    }
    private func extractedSource(_ id: UUID, expectedReceiptSHA256: String) throws -> StoredWindowsDriverExtractedSource {
        guard let source = extractedSources.first(where: { $0.review.id == id &&
            $0.review.receiptSHA256 == expectedReceiptSHA256 }) else { throw WindowsServicingError.invalidSelection }
        try validateExtractedReceipt(source); return source
    }
    private func validateExtractedReceipt(_ source: StoredWindowsDriverExtractedSource) throws {
        guard let enrollment else { throw WindowsServicingError.workerUnavailable }
        try Self.validateExtractedReceipt(source, enrollment: enrollment)
    }
    private static func validateExtractedReceipt(_ source: StoredWindowsDriverExtractedSource, enrollment: Enrollment) throws {
        guard let tools = enrollment.policy.extractionTools,
              source.review.workerPublicKeySHA256 == enrollment.summary.publicKeySHA256,
              source.resultPayload.count <= WindowsDriverArchiveEvidence.maximumPayloadBytes,
              source.contextPayload.count <= 256 * 1_024,
              source.review.receiptSHA256 == WindowsServicingEncoding.sha256(source.resultPayload),
              try WindowsServicingEncoding.data(source.review.result) == source.resultPayload else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        let key = try WindowsServicingWorkerVerificationKey(data: enrollment.publicKey, algorithm: enrollment.summary.signatureAlgorithm)
        guard key.verify(source.resultSignature, payload: source.resultPayload),
              key.verify(source.contextSignature, payload: source.contextPayload) else { throw WindowsServicingError.invalidWorkerEvidence }
        let context = try JSONDecoder().decode(WindowsDriverExtractionContext.self, from: source.contextPayload)
        guard context.extractionTools == tools, enrollment.policy.approvedStacks.contains(context.stack),
              try WindowsServicingEncoding.data(context) == source.contextPayload else { throw WindowsServicingError.unsupportedWorker }
        try WindowsDriverArchiveEvidence.validate(source.review.result, context: context, request: source.review.request)
    }
    private static func makeArchiveTransport(_ value: Enrollment, store: WindowsServicingPrivateStore,
        runner: any CommandRunningWithStandardInput) throws -> (SSHWindowsDriverArchiveExtractionAdapter, WindowsDriverArchiveCoordinator)? {
        guard let tools = value.policy.extractionTools else { return nil }
        try tools.validate()
        let root = store.staging.appendingPathComponent("DriverExtraction", isDirectory: true)
        if mkdir(root.path, 0o700) != 0 && errno != EEXIST { throw WindowsServicingError.unsafeSource }
        let adapter = try SSHWindowsDriverArchiveExtractionAdapter(configuration: .init(hostAlias: value.summary.hostAlias,
            reviewedKnownHosts: store.root.appendingPathComponent("known-hosts-" + value.summary.knownHostsSHA256),
            knownHostsSHA256: value.summary.knownHostsSHA256, enrolledWorkerPublicKeySHA256: value.summary.publicKeySHA256,
            privateStagingRoot: root), publicKey: value.publicKey, signatureAlgorithm: value.summary.signatureAlgorithm, runner: runner)
        let coordinator = try WindowsDriverArchiveCoordinator(worker: adapter, publicKey: value.publicKey,
            algorithm: value.summary.signatureAlgorithm, approvedStacks: Set(value.policy.approvedStacks), tools: tools)
        return (adapter, coordinator)
    }

    private func requireIdle() throws {
        guard !mutation, physical == nil, archivePhysical == nil, operation?.phase != .cleanupRequired else { throw WindowsServicingError.busy }
    }
    private static func makeTransport(_ value: Enrollment, store: WindowsServicingPrivateStore,
                                      runner: any CommandRunningWithStandardInput) throws -> (SSHWindowsServicingWorkerAdapter, WindowsServicingWorkerCoordinator) {
        guard WindowsServicingEncoding.sha256(value.publicKey) == value.summary.publicKeySHA256,
              WindowsServicingEncoding.sha256(value.knownHosts) == value.summary.knownHostsSHA256,
              WindowsServicingEncoding.sha256(value.policyData) == value.summary.compatibilityPolicySHA256,
              try JSONDecoder().decode(WindowsServicingCompatibilityPolicy.self, from: value.policyData) == value.policy,
              value.policy.schemaVersion == 1, !value.policy.approvedStacks.isEmpty else { throw WindowsServicingError.invalidWorkerEvidence }
        let pinName = "known-hosts-" + value.summary.knownHostsSHA256
        try store.writeBytes(value.knownHosts, name: pinName)
        let adapter = try SSHWindowsServicingWorkerAdapter(configuration: .init(hostAlias: value.summary.hostAlias,
            reviewedKnownHosts: store.root.appendingPathComponent(pinName), knownHostsSHA256: value.summary.knownHostsSHA256,
            enrolledWorkerPublicKeySHA256: value.summary.publicKeySHA256, privateStagingRoot: store.staging), runner: runner)
        let coordinator = try WindowsServicingWorkerCoordinator(worker: adapter, enrolledWorkerPublicKey: value.publicKey,
            signatureAlgorithm: value.summary.signatureAlgorithm, approvedStacks: Set(value.policy.approvedStacks))
        return (adapter, coordinator)
    }
    private static func reviewedFile(_ url: URL, hash: String, maximum: Int) throws -> Data {
        guard WindowsServicingEncoding.isDigest(hash) else { throw WindowsServicingError.invalidSelection }
        let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw WindowsServicingError.unsafeSource }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true); defer { try? handle.close() }
        let seal = try ReadOnlyISODescriptorVerifier.seal(descriptor: fd, failureMessage: "The selected review file is not regular.")
        guard seal.byteCount > 0, seal.byteCount <= maximum else { throw WindowsServicingError.invalidSelection }
        let bytes = try handle.readToEnd() ?? Data()
        guard bytes.count == seal.byteCount, WindowsServicingEncoding.sha256(bytes) == hash,
              try ReadOnlyISODescriptorVerifier.seal(descriptor: fd, failureMessage: "The selected review file changed.") == seal else {
            throw WindowsServicingError.sourceChanged
        }
        return bytes
    }
    private func persist(_ result: WindowsServicingDerivedCandidate,
                         interruptionCheck: @escaping @Sendable () throws -> Void) async throws -> WindowsServicingCandidateReview {
        let candidate = try await store.persistCandidate(result, interruptionCheck: interruptionCheck)
        try validateCandidateReceipt(candidate)
        return candidate
    }
    private func validateCandidateReceipt(_ candidate: WindowsServicingCandidateReview) throws {
        guard let enrollment else { throw WindowsServicingError.workerUnavailable }
        try Self.validateCandidateReceipt(candidate, enrollment: enrollment)
    }
    private static func validateCandidateReceipt(_ candidate: WindowsServicingCandidateReview, enrollment: Enrollment) throws {
        guard candidate.workerPublicKeySHA256 == enrollment.summary.publicKeySHA256,
              candidate.id == candidate.manifest.jobID, candidate.output == candidate.receipt.output,
              candidate.workerResultPayload.count <= 256 * 1_024, candidate.workerContextPayload.count <= 256 * 1_024,
              candidate.manifest.packages.count <= 64,
              candidate.output.relativePath == "derived.wim",
              candidate.output.byteCount > 0, candidate.output.byteCount <= WindowsServicingPreparation.maximumWIMBytes,
              candidate.receipt.challenge.manifestSHA256 == (try WindowsServicingEncoding.digest(candidate.manifest)),
              candidate.receiptSHA256 == WindowsServicingEncoding.sha256(candidate.workerResultPayload),
              try WindowsServicingEncoding.data(candidate.receipt) == candidate.workerResultPayload else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        let key = try WindowsServicingWorkerVerificationKey(data: enrollment.publicKey, algorithm: enrollment.summary.signatureAlgorithm)
        let context = try JSONDecoder().decode(WindowsServicingWorkerContext.self, from: candidate.workerContextPayload)
        guard candidate.workerContextPayload.count <= 256 * 1_024,
              key.verify(candidate.workerResultSignature, payload: candidate.workerResultPayload),
              key.verify(candidate.workerContextSignature, payload: candidate.workerContextPayload),
              context.challenge == candidate.receipt.challenge,
              try WindowsServicingEncoding.data(context) == candidate.workerContextPayload,
              candidate.receipt.contextSHA256 == WindowsServicingEncoding.sha256(candidate.workerContextPayload),
              enrollment.policy.approvedStacks.contains(context.stack) else {
            throw WindowsServicingError.invalidWorkerEvidence
        }
        try WindowsServicingWorkerCoordinator.validateReceiptShape(candidate.receipt, context: context,
            manifest: candidate.manifest, requireFresh: false)
    }
}
