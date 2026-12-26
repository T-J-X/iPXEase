import Foundation
import Observation
import PXECore
import PXEServiceKit

struct StudioWindowsServicingProfileChoice: Identifiable, Equatable, Sendable {
    let id: UUID
    let profileRevision: UInt64
    let name: String
    let imageID: UUID
    let imageName: String
    let imageSHA256: String
    let imageByteCount: Int64
    let bootIndex: Int
    let driverSourceID: UUID
    let driverManifestSHA256: String

    static func choices(snapshot: StudioSnapshot) -> [Self] {
        snapshot.profiles.compactMap { profile in
            guard let imageID = profile.imageID,
                  let image = snapshot.images.first(where: { $0.id == imageID }),
                  image.family == .windows, image.readiness == .ready, !image.isReferencedOnly,
                  let payload = profile.customization?.windowsDriverPayload,
                  let driverSHA256 = payload.manifest.sha256,
                  let index = Int(image.metadata["windows.bootIndex"] ?? ""), (1...1_024).contains(index) else { return nil }
            return Self(id: profile.id, profileRevision: profile.revision, name: profile.name,
                imageID: image.id, imageName: image.presentationTitle, imageSHA256: image.checksum,
                imageByteCount: image.sizeBytes, bootIndex: index, driverSourceID: payload.sourceID, driverManifestSHA256: driverSHA256)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

@MainActor
struct StudioWindowsServicingEnvironment {
    var availability: () -> StudioControlAvailability
    var cleanupAvailability: () -> StudioControlAvailability
    var beginOperation: (String) throws -> UUID
    var beginCleanupOperation: (String) throws -> UUID
    var finishOperation: (UUID, StudioOperationOutcome) -> Void
    var choices: () -> [StudioWindowsServicingProfileChoice]
    var catalogRevision: (UUID) async throws -> UInt64
    var status: () async throws -> WindowsServicingWorkflowStatus
    var enroll: (WindowsServicingEnrollmentRequest) async throws -> Void
    var prepare: (WindowsServicingPreparationRequest) async throws -> WindowsServicingPlanReview
    var start: (UUID, String) async throws -> WindowsServicingCandidateReview
    var cancel: () async throws -> Void
    var reconcile: () async throws -> Void
    var candidateURL: (UUID, String) async throws -> URL
    var discardCandidate: (UUID, String) async throws -> Void
    var reveal: (URL) -> Void
    var prepareDriverArchive: (WindowsDriverArchivePreparationRequest) async throws -> WindowsDriverArchivePlanReview = { _ in throw WindowsServicingError.workerUnavailable }
    var startDriverArchive: (UUID, String) async throws -> WindowsDriverExtractedSourceReview = { _, _ in throw WindowsServicingError.workerUnavailable }
    var adoptExtractedSource: (UUID, String) async throws -> WindowsDriverSourceRecord = { _, _ in throw WindowsServicingError.workerUnavailable }
    var prepareExtractedPackage: (UUID, String, String) async throws -> URL = { _, _, _ in throw WindowsServicingError.workerUnavailable }
    var discardExtractedSource: (UUID, String) async throws -> Void = { _, _ in throw WindowsServicingError.workerUnavailable }
    var profileAttachmentChoices: () -> [StudioBootProfile] = { [] }
    var stageExtractedPackage: (StudioExtractedDriverPackageSelection, UUID) -> Bool = { _, _ in false }
    var testCandidateAvailability: (WindowsServicingCandidateReview) -> StudioControlAvailability = { _ in
        .disabled("This service has no prepared-candidate PC test route. Keep the derived WIM for review.")
    }
    var testCandidate: (WindowsServicingCandidateReview) -> Bool = { _ in false }
}

struct StudioWindowsServicingEnrollmentReview: Equatable, Sendable {
    let hostAlias: String
    let algorithm: WindowsServicingWorkerSignatureAlgorithm
    let knownHostsURL: URL
    let knownHostsSHA256: String
    let publicKeyURL: URL
    let publicKeySHA256: String
    let policyURL: URL
    let policySHA256: String
}

enum StudioWindowsServicingAction {
    case readFile(StudioWindowsServicingSourceGrant, StudioWindowsServicingFileKind)
    case reviewDriverArchive(StudioWindowsServicingSourceGrant, WindowsDriverArchiveFormat)
    case prepareDriverArchive
    case startDriverArchive(UUID, String)
    case adoptExtractedSource(UUID, String)
    case prepareExtractedPackage(UUID, String, String)
    case discardExtractedSource(UUID, String)
    case enroll(StudioWindowsServicingEnrollmentReview)
    case prepare
    case start(UUID, String)
    case reconcile
    case revealCandidate(UUID, String)
    case discardCandidate(UUID, String)

    var label: String {
        switch self {
        case .reviewDriverArchive: "Reviewing the selected driver archive…"
        case .prepareDriverArchive: "Verifying the selected driver extraction plan…"
        case .startDriverArchive: "Extracting driver sources on the enrolled worker…"
        case .adoptExtractedSource: "Adding the reviewed extracted source to Drivers inventory…"
        case .prepareExtractedPackage: "Preparing the selected flat driver package…"
        case .discardExtractedSource: "Discarding the selected extracted source…"
        case .readFile: "Reviewing the selected Windows preparation file…"
        case .enroll: "Saving the reviewed Windows worker enrollment…"
        case .prepare: "Verifying the selected image and driver plan…"
        case .start: "Preparing Windows on the enrolled worker…"
        case .reconcile: "Confirming the retained worker's cleanup…"
        case .revealCandidate: "Verifying the derived image for review…"
        case .discardCandidate: "Discarding the selected derived candidate…"
        }
    }
}

/// This controller has no transport, credentials, file descriptor authority,
/// qualification grant or PXE lifecycle. The current native service owns those
/// boundaries; the UI retains explicit selections and physical call admission.
@MainActor
@Observable
final class StudioWindowsServicingWorkflow {
    @ObservationIgnored private let environment: StudioWindowsServicingEnvironment
    @ObservationIgnored private var ownedTask: Task<Void, Never>?
    @ObservationIgnored private var cancelTask: Task<Void, Never>?
    @ObservationIgnored private var ownedLease: UUID?
    @ObservationIgnored private var statusGeneration: UInt64 = 0
    private var reviewedFiles: [StudioWindowsServicingFileKind: StudioWindowsServicingReviewedFile] = [:]
    private var storedPlan: WindowsServicingPlanReview?
    private var storedArchivePlan: WindowsDriverArchivePlanReview?
    private(set) var driverArchive: StudioWindowsDriverArchiveReviewedFile?
    private(set) var preparedExtractedPackage: StudioExtractedDriverPackageSelection?
    private var preparedChoice: StudioWindowsServicingProfileChoice?
    private var preparedHardwareSHA256: String?
    var hostAlias = "" { didSet { if hostAlias != oldValue { notice = nil } } }
    var algorithm: WindowsServicingWorkerSignatureAlgorithm = .rsaPSSSHA2563072
    var selectedProfileID: UUID?
    private(set) var status: WindowsServicingWorkflowStatus?
    private(set) var activeActionLabel: String?
    private(set) var isBusy = false
    private(set) var isCancelling = false
    private(set) var isRefreshing = false
    private(set) var failure: String?
    private(set) var notice: String?

    init(environment: StudioWindowsServicingEnvironment) { self.environment = environment }

    var choices: [StudioWindowsServicingProfileChoice] { environment.choices() }
    var selectedChoice: StudioWindowsServicingProfileChoice? { choices.first { $0.id == selectedProfileID } }
    var plan: WindowsServicingPlanReview? {
        guard let storedPlan, selectedChoice == preparedChoice,
              file(.hardwareInventory)?.sha256 == preparedHardwareSHA256 else { return nil }
        return storedPlan
    }
    var archivePlan: WindowsDriverArchivePlanReview? {
        guard let plan = storedArchivePlan, let archive = driverArchive,
              plan.request.input.sha256 == archive.sha256, plan.request.input.byteCount == archive.byteCount,
              plan.request.format == archive.format else { return nil }
        return plan
    }
    var profileAttachmentChoices: [StudioBootProfile] { environment.profileAttachmentChoices() }
    var needsCleanup: Bool { status?.operation?.phase == .cleanupRequired }

    func file(_ kind: StudioWindowsServicingFileKind) -> StudioWindowsServicingReviewedFile? { reviewedFiles[kind] }

    func enrollmentReview() throws -> StudioWindowsServicingEnrollmentReview {
        guard hostAlias.range(of: "^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$", options: .regularExpression) != nil,
              let pin = file(.knownHosts), let key = file(.publicKey), let policy = file(.compatibilityPolicy) else {
            throw SSHWindowsServicingError.invalidConfiguration
        }
        return .init(hostAlias: hostAlias, algorithm: algorithm,
            knownHostsURL: pin.url, knownHostsSHA256: pin.sha256,
            publicKeyURL: key.url, publicKeySHA256: key.sha256,
            policyURL: policy.url, policySHA256: policy.sha256)
    }

    private func basicAvailability(cleanup: Bool, verificationRepair: Bool = false) -> StudioControlAvailability {
        if isBusy || isCancelling || cancelTask != nil { return .disabled(isCancelling ? "Cancellation is pending. Wait for the owned worker call and cleanup response." : "Wait for the current Windows preparation operation to return.") }
        let admission = cleanup ? environment.cleanupAvailability() : environment.availability()
        guard admission.isEnabled else { return admission }
        guard status != nil else { return .disabled("Refresh Windows preparation status before continuing.") }
        if needsCleanup {
            if cleanup || (verificationRepair && status?.isVerificationRepairAllowed == true) { return admission }
            return .disabled("Reconcile the retained worker job to confirm process exit and WIM cleanup before another preparation action.")
        }
        if status?.isBusy == true { return .disabled("The service still owns Windows preparation work. Refresh its status or request cancellation.") }
        return admission
    }

    func availability(for action: StudioWindowsServicingAction) -> StudioControlAvailability {
        let cleanup: Bool
        if case .reconcile = action { cleanup = true } else { cleanup = false }
        let verificationRepair: Bool
        switch action {
        case .enroll: verificationRepair = true
        case .readFile(_, let kind): verificationRepair = kind != .hardwareInventory
        default: verificationRepair = false
        }
        let admission = basicAvailability(cleanup: cleanup, verificationRepair: verificationRepair)
        guard admission.isEnabled else { return admission }
        if needsCleanup && cleanup { return admission }
        switch action {
        case .enroll(let reviewed):
            if (try? enrollmentReview()) != reviewed { return .disabled("Review the current SSH alias and all three selected enrollment files again.") }
            if needsCleanup {
                guard let enrolled = status?.enrollment, reviewed.hostAlias == enrolled.hostAlias,
                      reviewed.knownHostsSHA256 == enrolled.knownHostsSHA256 else {
                    return .disabled("Verification repair must retain the saved SSH alias and exact host-key file digest. Review replacement public-key or policy inputs, then reconcile the retained job.")
                }
            }
        case .prepareDriverArchive:
            if status?.enrollment == nil { return .disabled("Enroll a reviewed Windows worker in Worker Setup first.") }
            if driverArchive == nil { return .disabled("Choose and review one ZIP or CAB driver archive.") }
        case .startDriverArchive(let id, let digest):
            if archivePlan?.id != id || archivePlan?.requestSHA256 != digest { return .disabled("Prepare and review the current archive extraction plan again.") }
        case .adoptExtractedSource(let id, let digest), .discardExtractedSource(let id, let digest):
            if extractedSource(id: id, receiptSHA256: digest) == nil { return .disabled("Refresh and review a current extracted source.") }
        case .prepareExtractedPackage(let id, let digest, let inf):
            guard let source = extractedSource(id: id, receiptSHA256: digest),
                  source.result.inventory.packages.contains(where: { $0.inf.relativePath == inf }) else {
                return .disabled("Choose a resolved INF package from the reviewed extracted source.")
            }
        case .reviewDriverArchive: break
        case .prepare:
            if status?.enrollment == nil { return .disabled("Review and enroll a Windows worker first.") }
            if selectedChoice == nil { return .disabled("Choose a prepared Windows profile with an attached driver package. Use Boot Profiles to prepare that selection.") }
            if file(.hardwareInventory) == nil { return .disabled("Select and review a hardware inventory JSON file for this driver plan.") }
        case .start(let id, let digest):
            if plan?.id != id || plan?.manifestSHA256 != digest { return .disabled("Prepare and review the current image, profile and driver plan again.") }
        case .reconcile: return .disabled("There is no retained job requiring cleanup recovery.")
        case .revealCandidate(let id, let digest), .discardCandidate(let id, let digest):
            if status?.candidates.contains(where: { $0.id == id && $0.output.sha256 == digest }) != true {
                return .disabled("Refresh and select a current derived candidate.")
            }
        case .readFile: break
        }
        return admission
    }

    func fileSelectionAvailability(for kind: StudioWindowsServicingFileKind) -> StudioControlAvailability {
        basicAvailability(cleanup: false, verificationRepair: kind != .hardwareInventory)
    }

    func extractedSource(id: UUID, receiptSHA256: String) -> WindowsDriverExtractedSourceReview? {
        status?.extractedSources.first { $0.id == id && $0.receiptSHA256 == receiptSHA256 }
    }

    func stageExtractedPackage(profileID: UUID) -> Bool {
        let admission = basicAvailability(cleanup: false)
        guard admission.isEnabled, let prepared = preparedExtractedPackage,
              let current = extractedSource(id: prepared.source.id, receiptSHA256: prepared.source.receiptSHA256),
              StudioExtractedDriverPackageSelection.matches(current, prepared.source),
              profileAttachmentChoices.contains(where: { $0.id == profileID }) else {
            failure = admission.isEnabled ? "Refresh the exact source and select a current Windows profile before reviewing attachment." : admission.help
            return false
        }
        return environment.stageExtractedPackage(prepared, profileID)
    }

    func qualificationAvailability(for candidate: WindowsServicingCandidateReview) -> StudioControlAvailability {
        let admission = basicAvailability(cleanup: false)
        guard admission.isEnabled else { return admission }
        guard let current = currentCandidate(matching: candidate) else {
            return .disabled("Refresh and review this exact derived candidate again before a PC test.")
        }
        return environment.testCandidateAvailability(current)
    }

    /// The host callback owns existing diagnostics and explicit PXE lifecycle.
    /// A servicing operation lease would conflict with that separate admission.
    @discardableResult
    func testCandidate(_ candidate: WindowsServicingCandidateReview) -> Bool {
        let admission = qualificationAvailability(for: candidate)
        guard admission.isEnabled, let current = currentCandidate(matching: candidate) else {
            failure = admission.help; return false
        }
        return environment.testCandidate(current)
    }

    private func currentCandidate(matching selected: WindowsServicingCandidateReview) -> WindowsServicingCandidateReview? {
        status?.candidates.first {
            $0.id == selected.id && $0.output == selected.output && $0.manifest == selected.manifest
                && $0.receipt == selected.receipt && $0.receiptSHA256 == selected.receiptSHA256
                && $0.workerPublicKeySHA256 == selected.workerPublicKeySHA256
                && $0.workerResultPayload == selected.workerResultPayload && $0.workerResultSignature == selected.workerResultSignature
                && $0.workerContextPayload == selected.workerContextPayload && $0.workerContextSignature == selected.workerContextSignature
        }
    }

    func start(_ action: StudioWindowsServicingAction) {
        guard ownedTask == nil, !isBusy, !isCancelling, cancelTask == nil else { return }
        ownedTask = Task { [self] in
            await perform(action)
            ownedTask = nil
        }
    }

    func cancel() {
        guard (isBusy || status?.isBusy == true), !isCancelling, cancelTask == nil else { return }
        // If no primary call holds the global lease, the cancellation request
        // owns its own cleanup lease. Otherwise perform joins this task before
        // releasing the existing lease, so delayed cancellation cannot reach a
        // newer job or escape Quit/update admission.
        let cancellationLease: UUID?
        if ownedLease == nil {
            let admission = environment.cleanupAvailability()
            guard admission.isEnabled else { failure = admission.help; return }
            do { cancellationLease = try environment.beginCleanupOperation("Requesting Windows worker cancellation…") }
            catch { failure = error.localizedDescription; return }
            isBusy = true
        } else { cancellationLease = nil }
        statusGeneration &+= 1
        isCancelling = true
        notice = "Cancellation requested. Waiting for the worker call and authenticated cleanup status."
        ownedTask?.cancel()
        cancelTask = Task { [self] in
            var outcome: StudioOperationOutcome = .succeeded
            defer {
                cancelTask = nil
                if let cancellationLease {
                    environment.finishOperation(cancellationLease, outcome)
                    isBusy = false; isCancelling = false
                }
            }
            do { try await environment.cancel() }
            catch { failure = error.localizedDescription; outcome = .failed(error.localizedDescription) }
            await refreshAfterOperation()
        }
    }

    /// Passive service status does not run SSH, prepare media or invent worker
    /// readiness. The caller can poll this during the separately owned job.
    func refreshStatus() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        let generation = statusGeneration
        defer { isRefreshing = false }
        do {
            let current = try await environment.status()
            try Task.checkCancellation()
            guard generation == statusGeneration else { return }
            status = current
        } catch {
            if generation == statusGeneration, !(error is CancellationError) { failure = error.localizedDescription }
        }
    }

    /// An owned mutation invalidates earlier polls. Joining this independent
    /// read retains physical admission even when the operator cancelled its UI
    /// task; a later cancellation read can supersede it without stale rollback.
    private func refreshAfterOperation() async {
        statusGeneration &+= 1
        let generation = statusGeneration
        let refresh = Task { [environment] in try await environment.status() }
        do {
            let current = try await refresh.value
            guard generation == statusGeneration else { return }
            statusGeneration &+= 1
            status = current
        } catch {
            if generation == statusGeneration, failure == nil { failure = error.localizedDescription }
        }
    }

    func perform(_ action: StudioWindowsServicingAction) async {
        let admission = availability(for: action)
        guard admission.isEnabled else { failure = admission.help; return }
        let lease: UUID
        do {
            if case .reconcile = action { lease = try environment.beginCleanupOperation(action.label) }
            else { lease = try environment.beginOperation(action.label) }
        } catch { failure = error.localizedDescription; return }
        ownedLease = lease
        statusGeneration &+= 1
        isBusy = true; activeActionLabel = action.label; isCancelling = false; failure = nil; notice = nil
        var outcome: StudioOperationOutcome = .succeeded
        defer {
            environment.finishOperation(lease, outcome)
            ownedLease = nil
            activeActionLabel = nil
            isBusy = false; isCancelling = false
        }
        do {
            try Task.checkCancellation()
            switch action {
            case .reviewDriverArchive(let grant, let format):
                let reviewed = try await StudioWindowsServicingReviewFiles.readArchive(grant: grant, format: format)
                try Task.checkCancellation()
                driverArchive = reviewed; storedArchivePlan = nil
                notice = "Archive identity reviewed. Extraction, signature and device compatibility remain separate checks."
            case .prepareDriverArchive:
                guard let archive = driverArchive else { throw WindowsServicingError.invalidSelection }
                storedArchivePlan = nil
                let result = try await environment.prepareDriverArchive(.init(sourceURL: archive.url,
                    expectedSHA256: archive.sha256, format: archive.format))
                withExtendedLifetime(archive.grant) {}
                try Task.checkCancellation()
                guard driverArchive?.sha256 == archive.sha256, driverArchive?.url == archive.url,
                      result.id == result.request.jobID, result.request.input.sha256 == archive.sha256,
                      result.request.input.byteCount == archive.byteCount, result.request.format == archive.format else {
                    throw WindowsServicingError.sourceChanged
                }
                storedArchivePlan = result
                notice = "Extraction plan prepared. Review its source and limits before starting the worker."
            case .startDriverArchive(let id, let digest):
                guard let plan = archivePlan, plan.id == id, plan.requestSHA256 == digest else { throw WindowsServicingError.sourceChanged }
                let result = try await environment.startDriverArchive(id, digest)
                guard result.id == id, result.request == plan.request,
                      result.result.requestSHA256 == digest, result.result.requiresReview else { throw WindowsServicingError.invalidOutput }
                storedArchivePlan = nil
                notice = "Extracted sources retained for review. Extraction does not verify driver signatures or qualify a boot profile."
            case .adoptExtractedSource(let id, let receipt):
                _ = try await environment.adoptExtractedSource(id, receipt)
                notice = "Added the reviewed source to Drivers inventory. Inventory is separate from delivery, signature and hardware qualification."
            case .prepareExtractedPackage(let id, let receipt, let inf):
                guard let source = extractedSource(id: id, receiptSHA256: receipt) else { throw WindowsServicingError.sourceChanged }
                let url = try await environment.prepareExtractedPackage(id, receipt, inf)
                try Task.checkCancellation()
                guard let current = extractedSource(id: id, receiptSHA256: receipt),
                      StudioExtractedDriverPackageSelection.matches(current, source) else { throw WindowsServicingError.sourceChanged }
                preparedExtractedPackage = .init(source: source, infRelativePath: inf, preparedDirectoryURL: url)
                notice = "Selected flat package prepared. Add it to a reviewed profile draft or keep it for later; no profile was saved or enabled."
            case .discardExtractedSource(let id, let receipt):
                try await environment.discardExtractedSource(id, receipt)
                if preparedExtractedPackage?.source.id == id { preparedExtractedPackage = nil }
                notice = "Extracted source discarded. The original archive and saved profiles remain intact."
            case .readFile(let grant, let kind):
                let reviewed = try await StudioWindowsServicingReviewFiles.read(grant: grant, kind: kind)
                try Task.checkCancellation()
                reviewedFiles[kind] = reviewed
                if kind == .hardwareInventory { storedPlan = nil }
                notice = "Selected file reviewed. Its digest is a source binding, not a worker or hardware qualification."
            case .enroll(let reviewed):
                guard (try enrollmentReview()) == reviewed else { throw WindowsServicingError.sourceChanged }
                let grants = reviewedFiles.values.map(\.grant)
                defer { withExtendedLifetime(grants) {} }
                try await environment.enroll(.init(hostAlias: reviewed.hostAlias,
                    knownHostsFileURL: reviewed.knownHostsURL, knownHostsSHA256: reviewed.knownHostsSHA256,
                    publicKeyFileURL: reviewed.publicKeyURL, publicKeySHA256: reviewed.publicKeySHA256,
                    signatureAlgorithm: reviewed.algorithm, compatibilityPolicyFileURL: reviewed.policyURL,
                    compatibilityPolicySHA256: reviewed.policySHA256))
                storedPlan = nil; storedArchivePlan = nil
                notice = needsCleanup
                    ? "Reviewed verification inputs repaired. Reconcile the retained challenge before preparing another job."
                    : "Reviewed enrollment saved. Worker identity and tool compatibility are authenticated when preparation starts."
            case .prepare:
                guard let choice = selectedChoice, let hardware = file(.hardwareInventory) else { throw WindowsServicingError.invalidSelection }
                storedPlan = nil
                let revision = try await environment.catalogRevision(choice.imageID)
                try Task.checkCancellation()
                guard selectedChoice == choice, file(.hardwareInventory)?.sha256 == hardware.sha256 else { throw WindowsServicingError.sourceChanged }
                let result = try await environment.prepare(.init(imageID: choice.imageID, profileID: choice.id,
                    expectedCatalogRevision: revision, imageIndex: choice.bootIndex,
                    hardwareInventoryURL: hardware.url, hardwareInventorySHA256: hardware.sha256))
                withExtendedLifetime(hardware.grant) {}
                try Task.checkCancellation()
                guard selectedChoice == choice, file(.hardwareInventory)?.sha256 == hardware.sha256,
                      result.id == result.manifest.jobID,
                      result.manifest.scope.catalogRevision == revision,
                      result.profileRevision == choice.profileRevision, result.imageSHA256 == choice.imageSHA256,
                      result.manifest.scope.sourceProfileRevision == choice.profileRevision,
                      result.manifest.scope.sourceImageSHA256 == choice.imageSHA256,
                      result.manifest.scope.sourceImageByteCount == choice.imageByteCount,
                      result.manifest.scope.imageID == choice.imageID, result.manifest.scope.profileID == choice.id,
                      result.manifest.target.index == choice.bootIndex,
                      result.manifest.scope.hardwareEvidenceSHA256 == hardware.sha256 else { throw WindowsServicingError.sourceChanged }
                preparedChoice = choice; preparedHardwareSHA256 = hardware.sha256; storedPlan = result
                notice = "Plan prepared from current source facts. Review it before starting the worker. Imported hardware inventory is not physical acceptance."
            case .start(let id, let digest):
                guard plan?.id == id, plan?.manifestSHA256 == digest else { throw WindowsServicingError.sourceChanged }
                let result = try await environment.start(id, digest)
                guard result.manifest.jobID == id else { throw WindowsServicingError.invalidOutput }
                storedPlan = nil
                notice = "Derived candidate retained for review. It still needs boot testing and is not enabled or published."
            case .reconcile:
                try await environment.reconcile()
                storedPlan = nil; storedArchivePlan = nil
                notice = "Worker cleanup confirmed. Prepare a fresh plan before retrying. Interrupted output was not accepted."
            case .revealCandidate(let id, let digest):
                let url = try await environment.candidateURL(id, digest)
                try Task.checkCancellation()
                environment.reveal(url)
                notice = "Derived candidate revealed for review. This grants no boot readiness or publication."
            case .discardCandidate(let id, let digest):
                try await environment.discardCandidate(id, digest)
                notice = "Selected derived candidate discarded. Original image and profile remain unchanged."
            }
        } catch {
            outcome = .failed(error.localizedDescription)
            failure = error is CancellationError
                ? "Preparation cancelled. Refresh or reconcile retained worker cleanup before retrying."
                : error.localizedDescription
        }
        // A new status task has its own cancellation state. Joining it retains
        // the lease until we know the service's durable recovery disposition.
        if let pendingCancellation = cancelTask { await pendingCancellation.value }
        await refreshAfterOperation()
        // Cancellation may have arrived during the final status suspension.
        // No suspension follows this join before the lease/state are released.
        if let pendingCancellation = cancelTask { await pendingCancellation.value }
    }
}
