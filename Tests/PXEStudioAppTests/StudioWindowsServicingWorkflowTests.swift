import Darwin
import Foundation
import PXECore
import Testing
@testable import PXEServiceKit
@testable import PXEStudioApp

/// Disposable file selections and injected service responses only. These tests
/// make no SSH, signing, servicing, qualification or physical-hardware claim.
@Suite("Windows preparation operator workflow", .serialized)
@MainActor
struct StudioWindowsServicingWorkflowTests {
    enum WrongPreparedFact: CaseIterable, Sendable { case profileRevision, originalImageSHA256, originalImageByteCount }
    @Test("opening the controller is inert; refresh reports saved status without preparation")
    func constructionAndPassiveStatusAreInert() async throws {
        let harness = try Harness()
        defer { harness.close() }
        let workflow = harness.makeWorkflow()
        #expect(harness.calls.isEmpty)
        #expect(workflow.status == nil)
        #expect(!workflow.availability(for: .prepare).isEnabled)
        await workflow.refreshStatus()
        #expect(harness.calls == ["status"])
        #expect(workflow.status?.enrollment?.hostAlias == "reviewed-worker")
        #expect(workflow.plan == nil)
        #expect(harness.activeLeases.isEmpty)
    }

    @Test("disabled prepared profiles remain selectable; incomplete media or payloads do not")
    func eligibilityDoesNotRequireEnablingAProfile() throws {
        var snapshot = try makeSnapshot()
        #expect(!snapshot.profiles[0].isEnabled)
        #expect(StudioWindowsServicingProfileChoice.choices(snapshot: snapshot).count == 1)
        snapshot.profiles[0].customization?.windowsDriverPayload = nil
        #expect(StudioWindowsServicingProfileChoice.choices(snapshot: snapshot).isEmpty)
        snapshot = try makeSnapshot()
        snapshot.images[0].readiness = .actionRequired
        #expect(StudioWindowsServicingProfileChoice.choices(snapshot: snapshot).isEmpty)
        snapshot = try makeSnapshot()
        snapshot.images[0].isReferencedOnly = true
        #expect(StudioWindowsServicingProfileChoice.choices(snapshot: snapshot).isEmpty)
        snapshot = try makeSnapshot()
        snapshot.images[0].metadata["windows.bootIndex"] = nil
        #expect(StudioWindowsServicingProfileChoice.choices(snapshot: snapshot).isEmpty)
    }

    @Test("enrollment is a distinct reviewed action and a changed alias invalidates its confirmation")
    func enrollmentReviewIsFreshAndSeparate() async throws {
        let harness = try Harness(enrolled: false)
        defer { harness.close() }
        let workflow = harness.makeWorkflow()
        await workflow.refreshStatus()
        try await selectEnrollmentFiles(workflow, harness: harness)
        workflow.hostAlias = "reviewed-worker"
        workflow.algorithm = .ed25519
        let reviewed = try workflow.enrollmentReview()
        workflow.hostAlias = "different-worker"
        await workflow.perform(.enroll(reviewed))
        #expect(!harness.calls.contains("enroll"))
        #expect(harness.activeLeases.isEmpty)
        workflow.hostAlias = reviewed.hostAlias
        await workflow.perform(.enroll(reviewed))
        #expect(harness.calls.filter { $0 == "enroll" }.count == 1)
        #expect(!harness.calls.contains("prepare") && !harness.calls.contains("start"))
        #expect(workflow.status?.enrollment != nil)
        #expect(workflow.notice?.contains("checked before servicing") == true
            || workflow.notice?.contains("authenticated when preparation starts") == true)
    }

    @Test("a reviewed plan uses the authoritative catalog revision and changed selections cannot start it")
    func planBindsFreshFactsAndSelection() async throws {
        let harness = try Harness()
        defer { harness.close() }
        let workflow = harness.makeWorkflow()
        try await prepare(workflow, harness: harness)
        let plan = try #require(workflow.plan)
        #expect(harness.lastPreparation?.expectedCatalogRevision == 42)
        #expect(harness.lastPreparation?.imageIndex == 2)
        #expect(harness.lastPreparation?.profileID == harness.choices[0].id)
        #expect(!harness.calls.contains("start"))
        harness.choices[0] = replacing(harness.choices[0], revision: 2)
        #expect(workflow.plan == nil)
        await workflow.perform(.start(plan.id, plan.manifestSHA256))
        #expect(!harness.calls.contains("start"))
        #expect(harness.activeLeases.isEmpty)
    }

    @Test("returned plan facts must match the selected current source", arguments: WrongPreparedFact.allCases)
    func returnedPlanCannotSubstituteSourceFacts(_ wrongFact: WrongPreparedFact) async throws {
        let harness = try Harness()
        defer { harness.close() }
        let workflow = harness.makeWorkflow()
        await workflow.refreshStatus()
        workflow.selectedProfileID = harness.choices[0].id
        await workflow.perform(.readFile(.init(url: harness.hardwareURL), .hardwareInventory))
        harness.wrongPreparedFact = wrongFact
        await workflow.perform(.prepare)
        #expect(workflow.plan == nil && workflow.failure != nil)
        #expect(!harness.calls.contains("start"))
        #expect(harness.activeLeases.isEmpty)
    }

    @Test("replacement hardware inventory invalidates an earlier reviewed plan")
    func inventoryReplacementInvalidatesPlan() async throws {
        let harness = try Harness()
        defer { harness.close() }
        let workflow = harness.makeWorkflow()
        try await prepare(workflow, harness: harness)
        let old = try #require(workflow.plan)
        let replacement = try harness.write("replacement.json", JSONEncoder().encode(
            WindowsDriverTargetInventory(architecture: .x86_64, operatingSystem: "Windows 11",
                                         hardwareIDs: ["PCI\\VEN_8086&DEV_1235"])))
        await workflow.perform(.readFile(.init(url: replacement), .hardwareInventory))
        #expect(workflow.plan == nil)
        await workflow.perform(.start(old.id, old.manifestSHA256))
        #expect(!harness.calls.contains("start"))
    }

    @Test("Cancel retains the lease until the physical start call returns; cleanup is explicit")
    func cancellationRetainsPhysicalAdmission() async throws {
        let harness = try Harness()
        defer { harness.close() }
        let workflow = harness.makeWorkflow()
        try await prepare(workflow, harness: harness)
        let plan = try #require(workflow.plan)
        harness.suspendStart = true
        workflow.start(.start(plan.id, plan.manifestSHA256))
        defer { harness.releaseStart() }
        let began = await waitUntil { harness.startContinuation != nil }
        try #require(began)
        #expect(workflow.isBusy && harness.activeLeases.count == 1)
        workflow.cancel()
        let cancellationCalled = await waitUntil { harness.calls.contains("cancel") }
        try #require(cancellationCalled)
        #expect(workflow.isBusy && harness.activeLeases.count == 1)
        #expect(!workflow.availability(for: .prepare).isEnabled)
        harness.serviceStatus = harness.cleanupStatus(jobID: plan.id)
        harness.releaseStart()
        let ended = await waitUntil { !workflow.isBusy && harness.activeLeases.isEmpty }
        try #require(ended)
        #expect(workflow.needsCleanup)
        #expect(!workflow.availability(for: .prepare).isEnabled)
        #expect(workflow.availability(for: .reconcile).isEnabled)
        #expect(harness.calls.filter { $0 == "start" }.count == 1)
        await workflow.perform(.reconcile)
        #expect(!workflow.needsCleanup && workflow.plan == nil)
        #expect(harness.calls.filter { $0 == "start" }.count == 1)
    }

    @Test("a delayed cancel cannot escape admission after its original start call completes")
    func startCompletionWaitsForPendingCancel() async throws {
        let harness = try Harness()
        defer { harness.close() }
        let workflow = harness.makeWorkflow()
        try await prepare(workflow, harness: harness)
        let plan = try #require(workflow.plan)
        harness.suspendStart = true; harness.suspendCancel = true
        workflow.start(.start(plan.id, plan.manifestSHA256))
        defer { harness.releaseStart(); harness.releaseCancel() }
        let began = await waitUntil { harness.startContinuation != nil }
        try #require(began)
        workflow.cancel()
        let cancelBegan = await waitUntil { harness.cancelContinuation != nil }
        try #require(cancelBegan)
        harness.completeStart(jobID: plan.id)
        // Observe idle service status while its cancellation remains physically
        // suspended. The UI must still own admission, independent of that status.
        await workflow.refreshStatus()
        #expect(workflow.status?.isBusy == false)
        #expect(workflow.isBusy && workflow.isCancelling)
        #expect(harness.activeLeases.count == 1)
        #expect(!workflow.availability(for: .prepare).isEnabled)
        let prepareCalls = harness.calls.filter { $0 == "prepare" }.count
        await workflow.perform(.prepare)
        workflow.start(.prepare)
        #expect(harness.calls.filter { $0 == "prepare" }.count == prepareCalls)
        #expect(harness.calls.filter { $0 == "start" }.count == 1)
        harness.releaseCancel()
        let ended = await waitUntil { !workflow.isBusy && !workflow.isCancelling && harness.activeLeases.isEmpty }
        try #require(ended)
        #expect(harness.calls.filter { $0 == "cancel" }.count == 1)
        #expect(workflow.availability(for: .prepare).isEnabled)
    }

    @Test("standalone cancellation has a global lease; recovery remains available after owner changes")
    func retainedJobCleanupHasIndependentAdmission() async throws {
        let harness = try Harness()
        defer { harness.close() }
        let jobID = UUID()
        harness.serviceStatus = .init(enrollment: Harness.enrollment,
            operation: .init(jobID: jobID, phase: .servicing, challenge: nil,
                             manifestSHA256: Harness.digest, message: "Retained fixture job"),
            candidates: [], isBusy: true, isVerificationRepairAllowed: false)
        let workflow = harness.makeWorkflow()
        await workflow.refreshStatus()
        harness.admission = .disabled("Management ownership changed.")
        harness.suspendCancel = true
        workflow.cancel()
        defer { harness.releaseCancel() }
        let began = await waitUntil { harness.cancelContinuation != nil }
        try #require(began)
        #expect(workflow.isBusy && workflow.isCancelling && harness.activeLeases.count == 1)
        harness.serviceStatus = harness.cleanupStatus(jobID: jobID)
        harness.releaseCancel()
        let ended = await waitUntil { !workflow.isBusy && harness.activeLeases.isEmpty }
        try #require(ended)
        #expect(workflow.needsCleanup)
        #expect(workflow.availability(for: .reconcile).isEnabled)
        #expect(!workflow.availability(for: .prepare).isEnabled)
        await workflow.perform(.reconcile)
        #expect(harness.calls.contains("reconcile"))
        #expect(!workflow.needsCleanup && harness.activeLeases.isEmpty)
    }

    @Test("verification repair is scoped to unchanged host pins and never releases the retained job")
    func verificationRepairPreservesCleanupAndPins() async throws {
        let harness = try Harness()
        defer { harness.close() }
        let workflow = harness.makeWorkflow()
        await workflow.refreshStatus()
        try await selectEnrollmentFiles(workflow, harness: harness)
        workflow.hostAlias = "reviewed-worker"; workflow.algorithm = .ed25519
        let reviewed = try workflow.enrollmentReview()
        let enrollment = WindowsServicingEnrollmentSummary(hostAlias: reviewed.hostAlias,
            publicKeySHA256: reviewed.publicKeySHA256, knownHostsSHA256: reviewed.knownHostsSHA256,
            compatibilityPolicySHA256: reviewed.policySHA256, signatureAlgorithm: reviewed.algorithm)
        let cleanup = harness.cleanupStatus(jobID: UUID())
        harness.serviceStatus = .init(enrollment: enrollment, operation: cleanup.operation,
            candidates: [], isBusy: true, isVerificationRepairAllowed: true)
        await workflow.refreshStatus()
        #expect(workflow.fileSelectionAvailability(for: .publicKey).isEnabled)
        #expect(!workflow.fileSelectionAvailability(for: .hardwareInventory).isEnabled)
        workflow.hostAlias = "different-worker"
        let different = try workflow.enrollmentReview()
        #expect(!workflow.availability(for: .enroll(different)).isEnabled)
        workflow.hostAlias = reviewed.hostAlias
        #expect(workflow.availability(for: .enroll(reviewed)).isEnabled)
        await workflow.perform(.enroll(reviewed))
        #expect(workflow.needsCleanup)
        #expect(!workflow.availability(for: .prepare).isEnabled)
        #expect(workflow.availability(for: .reconcile).isEnabled)
        #expect(!harness.calls.contains("start"))
        harness.serviceStatus = .init(enrollment: enrollment, operation: cleanup.operation,
            candidates: [], isBusy: true, isVerificationRepairAllowed: false)
        await workflow.refreshStatus()
        #expect(!workflow.availability(for: .enroll(reviewed)).isEnabled)
        #expect(!workflow.fileSelectionAvailability(for: .publicKey).isEnabled)
    }

    @Test("a poll begun before servicing cannot overwrite its newer durable result")
    func stalePassiveRefreshDoesNotReplaceCompletedCandidate() async throws {
        let harness = try Harness()
        defer { harness.close() }
        let workflow = harness.makeWorkflow()
        try await prepare(workflow, harness: harness)
        let plan = try #require(workflow.plan)
        let oldStatus = harness.serviceStatus
        harness.suspendNextStatus = true
        let poll = Task { await workflow.refreshStatus() }
        defer { harness.releaseStatus(oldStatus); poll.cancel() }
        let began = await waitUntil { harness.statusContinuation != nil }
        try #require(began)
        await workflow.perform(.start(plan.id, plan.manifestSHA256))
        #expect(workflow.status?.candidates.count == 1)
        harness.releaseStatus(oldStatus)
        await poll.value
        #expect(workflow.status?.candidates.count == 1)
        #expect(!workflow.isBusy && harness.activeLeases.isEmpty)
    }

    @Test("failed source review retains the last selection and never starts a worker")
    func failedFileSelectionKeepsCurrentReview() async throws {
        let harness = try Harness()
        defer { harness.close() }
        let workflow = harness.makeWorkflow()
        await workflow.refreshStatus()
        await workflow.perform(.readFile(.init(url: harness.hardwareURL), .hardwareInventory))
        let digest = try #require(workflow.file(.hardwareInventory)?.sha256)
        let invalid = try harness.write("invalid.json", Data("{}".utf8))
        await workflow.perform(.readFile(.init(url: invalid), .hardwareInventory))
        #expect(workflow.file(.hardwareInventory)?.sha256 == digest)
        #expect(workflow.failure != nil)
        #expect(harness.activeLeases.isEmpty)
        #expect(!harness.calls.contains("prepare") && !harness.calls.contains("start"))
    }

    @Test("a finished candidate remains unqualified; reveal and discard use exact backend identities")
    func candidatesDoNotPromoteMedia() async throws {
        let harness = try Harness()
        defer { harness.close() }
        let workflow = harness.makeWorkflow()
        try await prepare(workflow, harness: harness)
        let plan = try #require(workflow.plan)
        await workflow.perform(.start(plan.id, plan.manifestSHA256))
        let candidate = try #require(workflow.status?.candidates.first)
        #expect(candidate.requiresRequalification)
        #expect(workflow.plan == nil)
        #expect(workflow.notice?.contains("not enabled or published") == true)
        await workflow.perform(.revealCandidate(candidate.id, String(repeating: "f", count: 64)))
        #expect(harness.revealed.isEmpty)
        await workflow.perform(.revealCandidate(candidate.id, candidate.output.sha256))
        #expect(harness.revealed == [harness.root.appendingPathComponent("derived.wim")])
        await workflow.perform(.discardCandidate(candidate.id, candidate.output.sha256))
        #expect(workflow.status?.candidates.isEmpty == true)
        #expect(harness.calls.filter { $0 == "discard" }.count == 1)
        #expect(!harness.calls.contains("import") && !harness.calls.contains("enable")
            && !harness.calls.contains("publish") && !harness.calls.contains("server-start"))
    }

    @Test("candidate testing requires the current exact receipt and separate host admission")
    func explicitCandidateTestDoesNotUseServicingLease() async throws {
        let harness = try Harness()
        defer { harness.close() }
        let workflow = harness.makeWorkflow()
        try await prepare(workflow, harness: harness)
        let plan = try #require(workflow.plan)
        await workflow.perform(.start(plan.id, plan.manifestSHA256))
        let selected = try #require(workflow.status?.candidates.first)
        #expect(!workflow.qualificationAvailability(for: selected).isEnabled)
        #expect(!workflow.testCandidate(selected))
        #expect(!harness.calls.contains("test-candidate"))
        harness.qualificationAdmission = .enabled("Explicit attended fixture callback is available.")
        #expect(workflow.testCandidate(selected))
        #expect(harness.calls.filter { $0 == "test-candidate" }.count == 1)
        #expect(harness.activeLeases.isEmpty)
        let replaced = WindowsServicingCandidateReview(id: selected.id, manifest: selected.manifest,
            receipt: selected.receipt, output: selected.output, receiptSHA256: String(repeating: "b", count: 64),
            workerPublicKeySHA256: selected.workerPublicKeySHA256, workerResultPayload: selected.workerResultPayload,
            workerResultSignature: selected.workerResultSignature,
            workerContextPayload: selected.workerContextPayload,
            workerContextSignature: selected.workerContextSignature)
        harness.serviceStatus = .init(enrollment: harness.serviceStatus.enrollment, operation: nil,
            candidates: [replaced], isBusy: false, isVerificationRepairAllowed: false)
        await workflow.refreshStatus()
        #expect(!workflow.testCandidate(selected))
        #expect(harness.calls.filter { $0 == "test-candidate" }.count == 1)
    }

    @Test("private preparation has no independent Stop-first restriction")
    func noInventedServerLock() async throws {
        let harness = try Harness()
        defer { harness.close() }
        let workflow = harness.makeWorkflow()
        try await prepare(workflow, harness: harness)
        #expect(workflow.availability(for: .prepare).isEnabled)
        harness.admission = .disabled("Management ownership changed; refresh authorization.")
        #expect(!workflow.availability(for: .prepare).isEnabled)
        #expect(workflow.availability(for: .prepare).help.contains("ownership"))
    }

    private func prepare(_ workflow: StudioWindowsServicingWorkflow, harness: Harness) async throws {
        await workflow.refreshStatus()
        workflow.selectedProfileID = harness.choices[0].id
        await workflow.perform(.readFile(.init(url: harness.hardwareURL), .hardwareInventory))
        try #require(workflow.file(.hardwareInventory) != nil)
        await workflow.perform(.prepare)
        try #require(workflow.plan != nil)
    }

    private func selectEnrollmentFiles(_ workflow: StudioWindowsServicingWorkflow, harness: Harness) async throws {
        let pin = try harness.write("known_hosts", Data("reviewed-worker ssh-ed25519 TEST-PUBLIC-HOST-KEY\n".utf8))
        let key = try harness.write("public-key.bin", Data(repeating: 0x42, count: 32))
        let stack = WindowsServicingWorkerStack(hostOSBuild: "26100.1000", hostArchitecture: .x86_64,
            targetArchitecture: .x86_64, adkVersion: "10.1.26100.1", winPEVersion: "10.1.26100.1",
            dismVersion: "10.0.26100.1", dismExecutableSHA256: Harness.digest, dismAPISHA256: Harness.digest,
            signToolSHA256: Harness.digest, patchEvidenceSHA256: Harness.digest, compatibilityReviewSHA256: Harness.digest)
        let policy = try harness.write("policy.json", JSONEncoder().encode(
            WindowsServicingCompatibilityPolicy(schemaVersion: 1, approvedStacks: [stack])))
        for (url, kind) in [(pin, StudioWindowsServicingFileKind.knownHosts), (key, .publicKey), (policy, .compatibilityPolicy)] {
            await workflow.perform(.readFile(.init(url: url), kind))
            try #require(workflow.file(kind) != nil)
        }
    }

    private func waitUntil(_ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !condition() && ContinuousClock.now < deadline {
            do { try await Task.sleep(for: .milliseconds(10)) } catch { return false }
        }
        return condition()
    }

    private func replacing(_ choice: StudioWindowsServicingProfileChoice, revision: UInt64) -> StudioWindowsServicingProfileChoice {
        .init(id: choice.id, profileRevision: revision, name: choice.name, imageID: choice.imageID,
              imageName: choice.imageName, imageSHA256: choice.imageSHA256, imageByteCount: choice.imageByteCount, bootIndex: choice.bootIndex,
              driverSourceID: choice.driverSourceID, driverManifestSHA256: choice.driverManifestSHA256)
    }

    private func makeSnapshot() throws -> StudioSnapshot { try Harness.snapshot() }

    @MainActor
    private final class Harness {
        static let digest = String(repeating: "a", count: 64)
        let root: URL
        let hardwareURL: URL
        var choices: [StudioWindowsServicingProfileChoice]
        var calls: [String] = []
        var activeLeases: Set<UUID> = []
        var admission: StudioControlAvailability = .enabled("Explicit private candidate preparation is available.")
        var cleanupAdmission: StudioControlAvailability = .enabled("Retained-job cleanup remains available.")
        var qualificationAdmission: StudioControlAvailability = .disabled("No candidate test fixture has been explicitly admitted.")
        var serviceStatus: WindowsServicingWorkflowStatus
        var lastPreparation: WindowsServicingPreparationRequest?
        var wrongPreparedFact: WrongPreparedFact?
        var revealed: [URL] = []
        var suspendStart = false
        var suspendCancel = false
        var cancelContinuation: CheckedContinuation<Void, Never>?
        var suspendNextStatus = false
        var statusContinuation: CheckedContinuation<WindowsServicingWorkflowStatus, Never>?
        var startContinuation: CheckedContinuation<WindowsServicingCandidateReview, any Error>?

        init(enrolled: Bool = true) throws {
            // Foundation's resolver keeps the /var alias on this host.
            // Production O_NOFOLLOW requires the actual POSIX ancestry.
            let temporaryPath = FileManager.default.temporaryDirectory.path
            guard let physicalPath = temporaryPath.withCString({ Darwin.realpath($0, nil) }) else {
                throw CocoaError(.fileReadUnknown)
            }
            defer { Darwin.free(physicalPath) }
            root = URL(fileURLWithPath: String(cString: physicalPath), isDirectory: true)
                .appendingPathComponent("SW07-operator-test-" + UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            hardwareURL = root.appendingPathComponent("hardware.json")
            try JSONEncoder().encode(WindowsDriverTargetInventory(architecture: .x86_64,
                operatingSystem: "Windows 11", hardwareIDs: ["PCI\\VEN_8086&DEV_1234"])).write(to: hardwareURL)
            choices = StudioWindowsServicingProfileChoice.choices(snapshot: try Self.snapshot())
            serviceStatus = .init(enrollment: enrolled ? Self.enrollment : nil, operation: nil, candidates: [], isBusy: false, isVerificationRepairAllowed: false)
        }

        static var enrollment: WindowsServicingEnrollmentSummary {
            .init(hostAlias: "reviewed-worker", publicKeySHA256: digest, knownHostsSHA256: digest,
                  compatibilityPolicySHA256: digest, signatureAlgorithm: .ed25519)
        }

        static func snapshot() throws -> StudioSnapshot {
            var value = StudioSnapshot.empty
            let image = StudioBootImage(id: UUID(), name: "Fixture Windows", release: "Test", family: .windows,
                architecture: "x86_64", sizeBytes: 128, readiness: .ready, secureBoot: false,
                checksum: digest, importedAt: .now, metadata: ["windows.bootIndex": "2"])
            let sourceID = UUID()
            let customization = BootInstallCustomizationProfile(driverSourceID: sourceID, windowsDriverPayload: .init(
                sourceID: sourceID, manifest: .init(kind: .metadata,
                    relativePath: try ManagedRelativePath("DriverPayloads/\(sourceID.uuidString)/manifest.json"),
                    byteCount: 128, sha256: digest)))
            value.images = [image]
            value.profiles = [.init(id: UUID(), name: "Disabled fixture profile", subtitle: "Fixture", imageID: image.id,
                isEnabled: false, isDefault: false, timeoutSeconds: 8, firmware: "UEFI x64", customization: customization)]
            value.phase = .online // Private candidate work does not mutate publication.
            return value
        }

        func makeWorkflow() -> StudioWindowsServicingWorkflow {
            .init(environment: .init(availability: { self.admission }, cleanupAvailability: { self.cleanupAdmission }, beginOperation: { _ in
                let id = UUID(); self.activeLeases.insert(id); return id
            }, beginCleanupOperation: { _ in
                let id = UUID(); self.activeLeases.insert(id); return id
            }, finishOperation: { id, _ in self.activeLeases.remove(id) }, choices: { self.choices },
            catalogRevision: { _ in self.calls.append("revision"); return 42 },
            status: {
                self.calls.append("status")
                if self.suspendNextStatus {
                    self.suspendNextStatus = false
                    return await withCheckedContinuation { self.statusContinuation = $0 }
                }
                return self.serviceStatus
            },
            enroll: { request in
                self.calls.append("enroll")
                self.serviceStatus = .init(enrollment: .init(hostAlias: request.hostAlias, publicKeySHA256: request.publicKeySHA256,
                    knownHostsSHA256: request.knownHostsSHA256, compatibilityPolicySHA256: request.compatibilityPolicySHA256,
                    signatureAlgorithm: request.signatureAlgorithm), operation: self.serviceStatus.operation,
                    candidates: self.serviceStatus.candidates, isBusy: self.serviceStatus.operation?.phase == .cleanupRequired,
                    isVerificationRepairAllowed: self.serviceStatus.isVerificationRepairAllowed)
            }, prepare: { request in
                self.calls.append("prepare"); self.lastPreparation = request
                return self.makePlan(request)
            }, start: { id, _ in
                self.calls.append("start")
                if self.suspendStart {
                    return try await withCheckedThrowingContinuation { self.startContinuation = $0 }
                }
                let candidate = self.makeCandidate(jobID: id)
                self.serviceStatus = .init(enrollment: self.serviceStatus.enrollment, operation: nil,
                    candidates: [candidate], isBusy: false, isVerificationRepairAllowed: false)
                return candidate
            }, cancel: {
                self.calls.append("cancel")
                if self.suspendCancel { await withCheckedContinuation { self.cancelContinuation = $0 } }
            }, reconcile: {
                self.calls.append("reconcile")
                self.serviceStatus = .init(enrollment: self.serviceStatus.enrollment, operation: nil, candidates: [], isBusy: false, isVerificationRepairAllowed: false)
            }, candidateURL: { _, _ in self.calls.append("candidate-url"); return self.root.appendingPathComponent("derived.wim") },
            discardCandidate: { id, _ in
                self.calls.append("discard")
                self.serviceStatus = .init(enrollment: self.serviceStatus.enrollment, operation: nil,
                    candidates: self.serviceStatus.candidates.filter { $0.id != id }, isBusy: false, isVerificationRepairAllowed: false)
            }, reveal: { self.revealed.append($0) },
            testCandidateAvailability: { _ in self.qualificationAdmission },
            testCandidate: { _ in self.calls.append("test-candidate"); return true }))
        }

        func write(_ name: String, _ bytes: Data) throws -> URL {
            let url = root.appendingPathComponent(name); try bytes.write(to: url); return url
        }

        func makePlan(_ request: WindowsServicingPreparationRequest) -> WindowsServicingPlanReview {
            let id = UUID()
            var manifest = manifest(jobID: id, hardwareSHA: request.hardwareInventorySHA256)
            switch wrongPreparedFact {
            case .profileRevision: manifest.scope.sourceProfileRevision += 1
            case .originalImageSHA256: manifest.scope.sourceImageSHA256 = String(repeating: "b", count: 64)
            case .originalImageByteCount: manifest.scope.sourceImageByteCount += 1
            case nil: break
            }
            return .init(id: id, manifest: manifest,
                         manifestSHA256: Self.digest, profileRevision: choices[0].profileRevision, imageSHA256: choices[0].imageSHA256)
        }

        func manifest(jobID: UUID, hardwareSHA: String = String(repeating: "a", count: 64)) -> WindowsServicingManifest {
            let choice = choices[0]
            return .init(jobID: jobID, scope: .init(imageID: choice.imageID, profileID: choice.id,
                catalogRevision: 42, generationID: UUID(), hardwareEvidenceSHA256: hardwareSHA,
                sourceImageSHA256: choice.imageSHA256, sourceImageByteCount: choice.imageByteCount,
                sourceProfileRevision: choice.profileRevision, target: .init(architecture: .x86_64, operatingSystem: "Windows 11", hardwareIDs: ["PCI\\VEN_8086&DEV_1234"])),
                input: .init(relativePath: "input.wim", byteCount: 128, sha256: Self.digest),
                target: .init(index: 2, architecture: .x86_64, build: 26_100, servicingBuild: 1,
                    edition: "WindowsPE", imageName: "Fixture Setup", installationType: "WindowsPE"), packages: [])
        }

        func makeCandidate(jobID: UUID) -> WindowsServicingCandidateReview {
            let manifest = manifest(jobID: jobID)
            let output = WindowsServicingFile(relativePath: "derived.wim", byteCount: 128, sha256: Self.digest)
            let receipt = WindowsServicingWorkerResult(challenge: .init(jobID: jobID, nonce: UUID(), manifestSHA256: Self.digest),
                contextSHA256: Self.digest, inputSHA256Before: Self.digest, inputSHA256After: Self.digest,
                output: output, target: manifest.target, signers: [], installedDrivers: [], logs: [])
            return .init(id: UUID(), manifest: manifest, receipt: receipt, output: output, receiptSHA256: Self.digest,
                workerPublicKeySHA256: Self.digest, workerResultPayload: Data("synthetic".utf8), workerResultSignature: Data(),
                workerContextPayload: Data("synthetic-context".utf8), workerContextSignature: Data())
        }

        func cleanupStatus(jobID: UUID) -> WindowsServicingWorkflowStatus {
            .init(enrollment: serviceStatus.enrollment, operation: .init(jobID: jobID, phase: .cleanupRequired,
                challenge: nil, manifestSHA256: Self.digest, message: "Fixture physical cleanup needs confirmation."),
                candidates: [], isBusy: true, isVerificationRepairAllowed: false)
        }

        func releaseStart() {
            let continuation = startContinuation; startContinuation = nil
            continuation?.resume(throwing: CancellationError())
        }
        func completeStart(jobID: UUID) {
            let candidate = makeCandidate(jobID: jobID)
            serviceStatus = .init(enrollment: serviceStatus.enrollment, operation: nil, candidates: [candidate], isBusy: false, isVerificationRepairAllowed: false)
            let continuation = startContinuation; startContinuation = nil
            continuation?.resume(returning: candidate)
        }
        func releaseCancel() {
            let continuation = cancelContinuation; cancelContinuation = nil
            continuation?.resume()
        }
        func releaseStatus(_ value: WindowsServicingWorkflowStatus) {
            let continuation = statusContinuation; statusContinuation = nil
            continuation?.resume(returning: value)
        }
        func close() { releaseStart(); releaseCancel(); releaseStatus(serviceStatus); try? FileManager.default.removeItem(at: root) }
    }
}
