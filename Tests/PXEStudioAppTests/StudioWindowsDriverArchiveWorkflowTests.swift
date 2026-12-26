import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit
@testable import PXEStudioApp

/// Injected responses and disposable archive bytes only: no extraction, SSH,
/// signature acceptance, device qualification or profile mutation is exercised.
@Suite("Driver archive operator workflow", .serialized)
@MainActor
struct StudioWindowsDriverArchiveWorkflowTests {
    @Test("opening and status refresh never start archive work")
    func passiveStatusIsInert() async throws {
        let fixture = try Fixture(); defer { fixture.close() }
        let workflow = fixture.makeWorkflow()
        #expect(fixture.calls.isEmpty)
        #expect(!workflow.availability(for: .prepareDriverArchive).isEnabled)
        await workflow.refreshStatus()
        #expect(fixture.calls == ["status"])
        #expect(workflow.driverArchive == nil && workflow.archivePlan == nil)
        #expect(fixture.leases.isEmpty)
    }

    @Test("reviewed archive changes invalidate the exact plan without starting extraction")
    func selectionInvalidatesPlan() async throws {
        let fixture = try Fixture(); defer { fixture.close() }
        let workflow = fixture.makeWorkflow()
        try await prepare(workflow, fixture)
        let original = try #require(workflow.archivePlan)
        await workflow.perform(.reviewDriverArchive(.init(url: fixture.secondURL), .cab))
        #expect(workflow.driverArchive?.format == .cab)
        #expect(workflow.archivePlan == nil)
        #expect(!workflow.availability(for: .startDriverArchive(original.id, original.requestSHA256)).isEnabled)
        #expect(!fixture.calls.contains("extract"))
        #expect(fixture.leases.isEmpty)
    }

    @Test("a prepared response must bind exact source bytes, format and job", arguments: [WrongPlan.sha256, .byteCount, .format, .job])
    func mismatchedPlanIsRejected(_ wrong: WrongPlan) async throws {
        let fixture = try Fixture(); defer { fixture.close() }
        fixture.wrongPlan = wrong
        let workflow = fixture.makeWorkflow()
        try await prepare(workflow, fixture)
        #expect(workflow.archivePlan == nil)
        #expect(workflow.failure != nil)
        #expect(!fixture.calls.contains("extract"))
        #expect(fixture.leases.isEmpty)
    }

    @Test("extraction retains review-only output; adoption and package preparation are separate")
    func resultRequiresExplicitNextActions() async throws {
        let fixture = try Fixture(); defer { fixture.close() }
        let workflow = fixture.makeWorkflow()
        try await extract(workflow, fixture)
        let source = try #require(workflow.status?.extractedSources.first)
        #expect(source.result.requiresReview)
        #expect(!fixture.calls.contains("adopt") && !fixture.calls.contains("package"))
        await workflow.perform(.adoptExtractedSource(source.id, source.receiptSHA256))
        #expect(fixture.calls.filter { $0 == "adopt" }.count == 1)
        #expect(!fixture.calls.contains("package"))
        #expect(workflow.preparedExtractedPackage == nil)
        await workflow.perform(.prepareExtractedPackage(source.id, source.receiptSHA256, "nested/driver.inf"))
        #expect(!fixture.calls.contains("package"))
        await workflow.perform(.prepareExtractedPackage(source.id, source.receiptSHA256, "driver.inf"))
        #expect(workflow.preparedExtractedPackage?.infRelativePath == "driver.inf")
        #expect(fixture.calls.filter { $0 == "package" }.count == 1)
        #expect(!fixture.calls.contains("save") && !fixture.calls.contains("enable") && !fixture.calls.contains("server-start"))
        #expect(fixture.leases.isEmpty)
    }

    @Test("receipt replacement prevents an old prepared source from being staged")
    func staleReceiptCannotAttach() async throws {
        let fixture = try Fixture(); defer { fixture.close() }
        let workflow = fixture.makeWorkflow()
        try await extract(workflow, fixture)
        let selected = try #require(workflow.status?.extractedSources.first)
        await workflow.perform(.prepareExtractedPackage(selected.id, selected.receiptSHA256, "driver.inf"))
        #expect(workflow.stageExtractedPackage(profileID: fixture.profileID))
        #expect(fixture.calls.filter { $0 == "stage" }.count == 1)
        #expect(fixture.leases.isEmpty)
        let changed = WindowsDriverExtractedSourceReview(id: selected.id, request: selected.request,
            result: selected.result, receiptSHA256: String(repeating: "f", count: 64), workerPublicKeySHA256: selected.workerPublicKeySHA256)
        fixture.sources = [changed]
        await workflow.refreshStatus()
        #expect(!workflow.stageExtractedPackage(profileID: fixture.profileID))
        #expect(fixture.calls.filter { $0 == "stage" }.count == 1)
        #expect(!workflow.availability(for: .adoptExtractedSource(selected.id, selected.receiptSHA256)).isEnabled)
        #expect(fixture.leases.isEmpty)
    }

    @Test("a response that suppresses operator review is rejected")
    func noImplicitReadyResponse() async throws {
        let fixture = try Fixture(); defer { fixture.close() }
        fixture.requiresReview = false
        let workflow = fixture.makeWorkflow()
        try await extract(workflow, fixture)
        #expect(workflow.failure != nil)
        #expect(!fixture.calls.contains("adopt") && !fixture.calls.contains("package"))
        #expect(fixture.leases.isEmpty)
    }

    @Test("archive cancellation keeps admission after extraction returns until queued cancel physically returns")
    func physicalCancellationRetainsLease() async throws {
        let fixture = try Fixture(); defer { fixture.close() }
        fixture.suspendExtraction = true; fixture.suspendCancel = true
        let workflow = fixture.makeWorkflow()
        try await prepare(workflow, fixture)
        let plan = try #require(workflow.archivePlan)
        workflow.start(.startDriverArchive(plan.id, plan.requestSHA256))
        defer { workflow.cancel(); fixture.releaseExtraction(plan); fixture.releaseCancel() }
        let extractionBegan = await waitUntil { fixture.extractionContinuation != nil }
        do { try #require(extractionBegan) } catch {
            workflow.cancel(); fixture.releaseExtraction(plan); fixture.releaseCancel()
            _ = await waitUntil { !workflow.isBusy && fixture.leases.isEmpty }
            throw error
        }
        workflow.cancel()
        let cancellationBegan = await waitUntil { fixture.cancelContinuation != nil }
        do { try #require(cancellationBegan) } catch {
            fixture.releaseExtraction(plan); fixture.releaseCancel()
            _ = await waitUntil { !workflow.isBusy && fixture.leases.isEmpty }
            throw error
        }
        fixture.releaseExtraction(plan)
        await Task.yield()
        #expect(workflow.isBusy && workflow.isCancelling && fixture.leases.count == 1)
        #expect(!workflow.availability(for: .prepareDriverArchive).isEnabled)
        workflow.start(.prepareDriverArchive)
        await Task.yield()
        #expect(fixture.calls.filter { $0 == "prepare" }.count == 1)
        fixture.releaseCancel()
        let drained = await waitUntil { !workflow.isBusy && !workflow.isCancelling && fixture.leases.isEmpty }
        try #require(drained)
    }

    @Test("cleanup preserves extraction inputs and blocks a new archive plan until reconciliation")
    func cleanupRecoveryIsASeparateAction() async throws {
        let fixture = try Fixture(); defer { fixture.close() }
        let workflow = fixture.makeWorkflow()
        await workflow.refreshStatus()
        await workflow.perform(.reviewDriverArchive(.init(url: fixture.archiveURL), .zip))
        fixture.operation = .init(jobID: UUID(), phase: .cleanupRequired, challenge: nil,
            manifestSHA256: Fixture.digest, message: "Fixture extraction cleanup pending.", kind: .driverArchiveExtraction)
        await workflow.refreshStatus()
        #expect(workflow.needsCleanup)
        #expect(!workflow.availability(for: .prepareDriverArchive).isEnabled)
        #expect(workflow.availability(for: .reconcile).isEnabled)
        await workflow.perform(.reconcile)
        #expect(!workflow.needsCleanup)
        #expect(workflow.driverArchive != nil && workflow.archivePlan == nil)
        #expect(workflow.availability(for: .prepareDriverArchive).isEnabled)
        #expect(fixture.leases.isEmpty)
    }

    private func prepare(_ workflow: StudioWindowsServicingWorkflow, _ fixture: Fixture) async throws {
        await workflow.refreshStatus()
        await workflow.perform(.reviewDriverArchive(.init(url: fixture.archiveURL), .zip))
        try #require(workflow.driverArchive != nil)
        await workflow.perform(.prepareDriverArchive)
    }
    private func extract(_ workflow: StudioWindowsServicingWorkflow, _ fixture: Fixture) async throws {
        try await prepare(workflow, fixture)
        let plan = try #require(workflow.archivePlan)
        await workflow.perform(.startDriverArchive(plan.id, plan.requestSHA256))
    }
    private func waitUntil(_ predicate: @MainActor () -> Bool) async -> Bool {
        let end = ContinuousClock.now.advanced(by: .seconds(2))
        while !predicate(), ContinuousClock.now < end {
            do { try await Task.sleep(for: .milliseconds(5)) } catch { return false }
        }
        return predicate()
    }

    enum WrongPlan: Equatable, Sendable { case sha256, byteCount, format, job }
    @MainActor
    private final class Fixture {
        static let digest = String(repeating: "a", count: 64)
        let root: URL
        let archiveURL: URL
        let secondURL: URL
        let profileID = UUID()
        let imageID = UUID()
        var calls: [String] = []
        var leases: Set<UUID> = []
        var sources: [WindowsDriverExtractedSourceReview] = []
        var operation: WindowsServicingOperationReview?
        var wrongPlan: WrongPlan?
        var requiresReview = true
        var suspendExtraction = false
        var suspendCancel = false
        var extractionContinuation: CheckedContinuation<WindowsDriverExtractedSourceReview, any Error>?
        var cancelContinuation: CheckedContinuation<Void, Never>?
        init() throws {
            // Foundation's resolver keeps the /var alias on this host.
            // Production O_NOFOLLOW requires the actual POSIX ancestry.
            let temporaryPath = FileManager.default.temporaryDirectory.path
            guard let physicalPath = temporaryPath.withCString({ Darwin.realpath($0, nil) }) else {
                throw CocoaError(.fileReadUnknown)
            }
            defer { Darwin.free(physicalPath) }
            root = URL(fileURLWithPath: String(cString: physicalPath), isDirectory: true).appendingPathComponent("driver-archive-ui-\(UUID())", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
            archiveURL = root.appendingPathComponent("synthetic.zip")
            secondURL = root.appendingPathComponent("synthetic.cab")
            try Data([0x50, 0x4b, 0x03, 0x04, 1, 2, 3]).write(to: archiveURL)
            try Data([0x4d, 0x53, 0x43, 0x46, 4, 5, 6]).write(to: secondURL)
        }
        func status() -> WindowsServicingWorkflowStatus {
            .init(enrollment: .init(hostAlias: "reviewed-worker", publicKeySHA256: Self.digest,
                knownHostsSHA256: Self.digest, compatibilityPolicySHA256: Self.digest, signatureAlgorithm: .ed25519),
                operation: operation, candidates: [], isBusy: operation?.phase == .cleanupRequired,
                isVerificationRepairAllowed: false, extractedSources: sources)
        }
        func makeWorkflow() -> StudioWindowsServicingWorkflow {
            var environment = StudioWindowsServicingEnvironment(
                availability: { .enabled("Synthetic operation admission.") }, cleanupAvailability: { .enabled("Synthetic cleanup admission.") },
                beginOperation: { _ in let id = UUID(); self.leases.insert(id); return id },
                beginCleanupOperation: { _ in let id = UUID(); self.leases.insert(id); return id },
                finishOperation: { id, _ in self.leases.remove(id) }, choices: { [] }, catalogRevision: { _ in 1 },
                status: { self.calls.append("status"); return self.status() }, enroll: { _ in throw WindowsServicingError.workerUnavailable },
                prepare: { _ in throw WindowsServicingError.workerUnavailable }, start: { _, _ in throw WindowsServicingError.workerUnavailable },
                cancel: {
                    self.calls.append("cancel")
                    if self.suspendCancel { await withCheckedContinuation { self.cancelContinuation = $0 } }
                }, reconcile: { self.calls.append("reconcile"); self.operation = nil },
                candidateURL: { _, _ in throw WindowsServicingError.invalidSelection },
                discardCandidate: { _, _ in throw WindowsServicingError.invalidSelection }, reveal: { _ in })
            environment.prepareDriverArchive = { request in
                self.calls.append("prepare")
                return try self.plan(request)
            }
            environment.startDriverArchive = { id, digest in
                self.calls.append("extract")
                let plan = try #require(self.lastPlan)
                #expect(plan.id == id && plan.requestSHA256 == digest)
                if self.suspendExtraction { return try await withCheckedThrowingContinuation { self.extractionContinuation = $0 } }
                let result = self.result(plan); self.sources = [result]; return result
            }
            environment.adoptExtractedSource = { id, digest in
                self.calls.append("adopt")
                let source = try #require(self.sources.first { $0.id == id && $0.receiptSHA256 == digest })
                return .init(id: source.id, sourceKind: .extractedDirectory, sourceName: "Synthetic extracted source",
                    displayHint: "Synthetic inventory only", sourceSHA256: digest, sourceByteCount: 64,
                    disposition: .inventoryReady, infRecordCount: 1, architectureCount: 1, hardwareIDCount: 1)
            }
            environment.prepareExtractedPackage = { _, _, _ in self.calls.append("package"); return self.root.appendingPathComponent("package") }
            environment.discardExtractedSource = { id, _ in self.calls.append("discard"); self.sources.removeAll { $0.id == id } }
            environment.profileAttachmentChoices = {
                [.init(id: self.profileID, name: "Reviewed disabled Windows draft", subtitle: "Windows", imageID: self.imageID,
                    isEnabled: false, isDefault: false, timeoutSeconds: 5, firmware: "UEFI x64", allowedFirmware: [.uefiX64],
                    windowsSMBMode: .authenticatedSession)]
            }
            environment.stageExtractedPackage = { _, _ in self.calls.append("stage"); return true }
            return .init(environment: environment)
        }
        var lastPlan: WindowsDriverArchivePlanReview?
        func plan(_ request: WindowsDriverArchivePreparationRequest) throws -> WindowsDriverArchivePlanReview {
            let bytes = try Data(contentsOf: request.sourceURL)
            let id = UUID()
            let identity = WindowsDriverArchiveExtractionRequest(schemaVersion: 1, jobID: wrongPlan == .job ? UUID() : id,
                nonce: UUID(), input: .init(relativePath: "source.zip", byteCount: Int64(bytes.count) + (wrongPlan == .byteCount ? 1 : 0),
                    sha256: wrongPlan == .sha256 ? String(repeating: "f", count: 64) : request.expectedSHA256),
                format: wrongPlan == .format ? .cab : request.format, maximumFiles: 2_048,
                maximumExpandedBytes: 4_294_967_296, maximumFileBytes: 536_870_912, maximumCompressionRatio: 100,
                expiresAt: Int64(Date().timeIntervalSince1970) + 3_600)
            let plan = WindowsDriverArchivePlanReview(id: id, request: identity, requestSHA256: Self.digest, sourceFilename: request.sourceURL.lastPathComponent)
            lastPlan = plan; return plan
        }
        func result(_ plan: WindowsDriverArchivePlanReview) -> WindowsDriverExtractedSourceReview {
            let inf = WindowsServicingFile(relativePath: "driver.inf", byteCount: 16, sha256: Self.digest)
            let cat = WindowsServicingFile(relativePath: "driver.cat", byteCount: 16, sha256: Self.digest)
            let sys = WindowsServicingFile(relativePath: "driver.sys", byteCount: 32, sha256: Self.digest)
            let package = WindowsDriverExtractionPackage(inf: inf, catalog: cat, payload: [sys], architecture: .x86_64,
                hardwareIDs: ["PCI\\VEN_8086&DEV_1234"], decoratedOSConstraints: ["NTamd64.10.0"])
            let result = WindowsDriverArchiveExtractionResult(challenge: .init(jobID: plan.id, nonce: plan.request.nonce, manifestSHA256: plan.requestSHA256),
                contextSHA256: Self.digest, requestSHA256: plan.requestSHA256, inputSHA256Before: plan.request.input.sha256,
                inputSHA256After: plan.request.input.sha256, extractionTools: .init(cabinetDLLSHA256: Self.digest, setupAPIDLLSHA256: Self.digest),
                files: [inf, cat, sys], inventory: .init(packages: [package], unresolved: []), requiresReview: requiresReview)
            return .init(id: plan.id, request: plan.request, result: result, receiptSHA256: Self.digest, workerPublicKeySHA256: Self.digest)
        }
        func releaseExtraction(_ plan: WindowsDriverArchivePlanReview) {
            let continuation = extractionContinuation; extractionContinuation = nil
            let source = result(plan); sources = [source]
            continuation?.resume(returning: source)
        }
        func releaseCancel() { let continuation = cancelContinuation; cancelContinuation = nil; continuation?.resume() }
        func close() {
            if let plan = lastPlan { releaseExtraction(plan) }
            releaseCancel()
            try? FileManager.default.removeItem(at: root)
        }
    }
}
