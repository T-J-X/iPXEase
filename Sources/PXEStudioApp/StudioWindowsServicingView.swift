import AppKit
import PXECore
import PXEServiceKit
import SwiftUI
import UniformTypeIdentifiers

/// One editable control tree retains selections and focus while the service
/// independently owns worker identity, source authority and physical cleanup.
struct StudioWindowsServicingView: View {
    @Environment(StudioAppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Bindable var workflow: StudioWindowsServicingWorkflow
    @State private var confirmation: Confirmation?
    @State private var isShowingConfirmation = false
    @State private var workerExportReceipt: StudioWindowsWorkerExportReceipt?
    @State private var workerExportFailure: String?

    private enum Confirmation {
        case enrollment(StudioWindowsServicingEnrollmentReview)
        case start(UUID, String)
        case discard(UUID, String)
        case testCandidate(WindowsServicingCandidateReview)

        var title: String {
            switch self {
            case .enrollment: "Enroll this reviewed Windows worker?"
            case .start: "Prepare this separate Windows candidate?"
            case .discard: "Discard this derived candidate?"
            case .testCandidate: "Test this derived candidate on a PC?"
            }
        }
        var detail: String {
            switch self {
            case .enrollment(let review):
                "Save the reviewed SSH alias \(review.hostAlias) and the exact host-key, worker public-key and compatibility-policy digests. This does not run SSH or confirm that the worker is ready."
            case .start:
                "Transfer the reviewed source copy and selected driver package to the enrolled Windows worker. The original ISO and boot profile remain intact. The resulting candidate still needs boot testing."
            case .discard:
                "Remove only this retained derived candidate and its private receipt. Original image and profile files remain intact."
            case .testCandidate:
                "Start an explicit attended network test using this exact prepared output and its servicing receipt. The original ISO stays intact. Windows Setup asks you to select the destination disk; completing installation changes that selected disk. This test does not establish qualification or normal menu readiness."
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Windows Preparation").font(.title2.weight(.semibold))
                    Text("Prepare Windows Setup with your selected drivers, then review and test the result.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }
                    .disabled(workflow.isBusy)
                    .accessibilityIdentifier("drivers.windowsPreparation.done")
            }.padding()
            Form {
                statusSection
                enrollmentSection
                preparationSection
                if let plan = workflow.plan { planSection(plan) }
                candidateSection
            }
            .formStyle(.grouped)
        }
        .frame(minWidth: 640, idealWidth: 760, minHeight: 420, idealHeight: 520, maxHeight: 560)
        .accessibilityIdentifier("drivers.windowsPreparation.sheet")
        .confirmationDialog(confirmation?.title ?? "Review Windows preparation", isPresented: $isShowingConfirmation) {
            switch confirmation {
            case .enrollment(let review):
                Button("Enroll Reviewed Worker") { workflow.start(.enroll(review)); confirmation = nil }
            case .start(let id, let digest):
                Button("Start Reviewed Preparation") { workflow.start(.start(id, digest)); confirmation = nil }
            case .discard(let id, let digest):
                Button("Discard Prepared Copy", role: .destructive) { workflow.start(.discardCandidate(id, digest)); confirmation = nil }
            case .testCandidate(let candidate):
                Button("Start Attended PC Test") {
                    if workflow.testCandidate(candidate) { dismiss() }
                    confirmation = nil
                }
            case nil: EmptyView()
            }
            Button("Cancel", role: .cancel) { confirmation = nil }
        } message: {
            Text(confirmation?.detail ?? "")
        }
        .task {
            while !Task.isCancelled {
                await workflow.refreshStatus()
                do { try await Task.sleep(for: .seconds(2)) } catch { break }
            }
        }
        .onChange(of: workflow.status?.enrollment?.hostAlias, initial: true) { _, alias in
            if workflow.hostAlias.isEmpty, let alias { workflow.hostAlias = alias }
        }
        .onDisappear { workflow.cancel() }
    }

    private var statusSection: some View {
        Section("Current status") {
            if let failure = workflow.failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).textSelection(.enabled)
                    .accessibilityIdentifier("drivers.windowsPreparation.failure")
            }
            if let notice = workflow.notice {
                Text(notice).font(.caption).foregroundStyle(.secondary)
                    .accessibilityIdentifier("drivers.windowsPreparation.notice")
            }
            if let operation = workflow.status?.operation {
                LabeledContent("Worker operation", value: phaseTitle(operation.phase))
                if let message = operation.message { Text(message).font(.caption).textSelection(.enabled) }
                DisclosureGroup("Job details") {
                    digest("Job identifier", operation.jobID.uuidString)
                    digest("Manifest SHA-256", operation.manifestSHA256)
                }
            } else {
                Text(workflow.status == nil ? "Refresh status to begin." : "No pending worker operation.")
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Refresh Status", systemImage: "arrow.clockwise") { Task { await workflow.refreshStatus() } }
                    .disabled(workflow.isRefreshing)
                    .accessibilityIdentifier("drivers.windowsPreparation.refresh")
                if workflow.isBusy || (workflow.status?.isBusy == true && !workflow.needsCleanup) {
                    ProgressView().controlSize(.small)
                    Button(workflow.isCancelling ? "Cancellation Requested" : "Cancel Preparation", role: .cancel) { workflow.cancel() }
                        .disabled(workflow.isCancelling)
                        .accessibilityIdentifier("drivers.windowsPreparation.cancel")
                }
                if workflow.needsCleanup {
                    actionButton("Check Worker Cleanup", action: .reconcile, identifier: "reconcile")
                }
            }
            if workflow.needsCleanup {
                if workflow.status?.isVerificationRepairAllowed == true {
                    Text("No source files were sent. If worker verification failed, review its public key or compatibility policy below. Keep the saved SSH alias and host-key file, then check worker cleanup before retrying.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Check worker cleanup before retrying. Preparation can continue once the worker has exited and released any mounted image. Interrupted output is not accepted.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var enrollmentSection: some View {
        Section("1. Review the Windows worker") {
            Text("Export the worker and follow its setup guide on your Windows PC. Use an existing SSH alias and SSH agent, then review the host-key, public-key and compatibility files below.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Export Windows Worker…", systemImage: "square.and.arrow.up") {
                workerExportFailure = nil
                do {
                    if let receipt = try model.exportWindowsWorker() { workerExportReceipt = receipt }
                } catch { workerExportFailure = error.localizedDescription }
            }
            .disabled(!model.windowsWorkerExportAvailability.isEnabled || workflow.isBusy)
            .help(model.windowsWorkerExportAvailability.help)
            .accessibilityIdentifier("drivers.windowsPreparation.exportWorker")
            if let workerExportFailure {
                Label(workerExportFailure, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange).textSelection(.enabled)
            }
            if let receipt = workerExportReceipt {
                Text("Windows worker and setup guide exported. Open the guide on your Windows servicing PC.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Show Exported Worker Folder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([receipt.directory])
                }
                .accessibilityIdentifier("drivers.windowsPreparation.revealExportedWorker")
            }
            if let enrolled = workflow.status?.enrollment {
                LabeledContent("Saved worker", value: enrolled.hostAlias)
                Text("Saving setup files does not verify the worker. IPXease checks its identity and tool versions before preparing files.")
                    .font(.caption).foregroundStyle(.secondary)
                DisclosureGroup("Saved enrollment digests") {
                    digest("SSH host-key file", enrolled.knownHostsSHA256)
                    digest("Worker public key", enrolled.publicKeySHA256)
                    digest("Compatibility policy", enrolled.compatibilityPolicySHA256)
                }
            }
            TextField("SSH host alias", text: $workflow.hostAlias)
                .disabled(workflow.isBusy)
                .accessibilityIdentifier("drivers.windowsPreparation.hostAlias")
            Picker("Worker result signature", selection: $workflow.algorithm) {
                Text("RSA-PSS SHA-256 · 3072-bit").tag(WindowsServicingWorkerSignatureAlgorithm.rsaPSSSHA2563072)
                Text("Ed25519").tag(WindowsServicingWorkerSignatureAlgorithm.ed25519)
            }.disabled(workflow.isBusy)
                .accessibilityIdentifier("drivers.windowsPreparation.algorithm")
            fileRow("Reviewed SSH host keys", kind: .knownHosts)
            fileRow("Worker public key", kind: .publicKey)
            Text("Use the public key only: PKCS#1 DER for RSA-PSS or 32 raw bytes for Ed25519. Private keys and SSH passwords are not accepted here.")
                .font(.caption).foregroundStyle(.secondary)
            fileRow("Reviewed compatibility policy", kind: .compatibilityPolicy)
            Text("The JSON policy must list actual reviewed x64 Windows, ADK, WinPE, DISM and signature-tool versions with their evidence digests.")
                .font(.caption).foregroundStyle(.secondary)
            let review = try? workflow.enrollmentReview()
            let availability = review.map { workflow.availability(for: .enroll($0)) }
                ?? .disabled("Enter the SSH alias and choose all three reviewed enrollment files.")
            Button(workflow.needsCleanup ? "Review Setup Repair…" : "Review Worker Setup…") {
                guard let review else { return }
                confirmation = .enrollment(review); isShowingConfirmation = true
            }.disabled(!availability.isEnabled).help(availability.help)
                .accessibilityIdentifier("drivers.windowsPreparation.reviewEnrollment")
            if !availability.isEnabled { Text(availability.help).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private var preparationSection: some View {
        Section("2. Select the image and driver plan") {
            Picker("Boot profile", selection: $workflow.selectedProfileID) {
                Text("Choose a prepared Windows profile").tag(UUID?.none)
                ForEach(workflow.choices) { choice in
                    Text("\(choice.name) · \(choice.imageName)").tag(Optional(choice.id))
                }
            }.disabled(workflow.isBusy)
                .accessibilityIdentifier("drivers.windowsPreparation.profile")
            if let selected = workflow.selectedChoice {
                LabeledContent("Boot WIM image index", value: String(selected.bootIndex))
                DisclosureGroup("Current selection identities") {
                    digest("Original ISO SHA-256", selected.imageSHA256)
                    digest("Driver manifest SHA-256", selected.driverManifestSHA256)
                }
            } else {
                Text("Choose a Windows profile with a prepared image and an attached INF/CAT driver package. Disabled profiles can be used here without enabling them.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Open Boot Profiles") { model.destination = .profiles; dismiss() }
                    .disabled(workflow.isBusy)
                    .accessibilityIdentifier("drivers.windowsPreparation.openProfiles")
            }
            fileRow("Imported hardware inventory JSON", kind: .hardwareInventory)
            Text("This imported inventory guides driver selection. It does not verify the target PC or confirm a successful boot.")
                .font(.caption).foregroundStyle(.secondary)
            actionButton("Prepare Plan for Review", action: .prepare, identifier: "prepare")
            let admission = workflow.availability(for: .prepare)
            if !admission.isEnabled { Text(admission.help).font(.caption).foregroundStyle(.secondary) }
            Text("Use the driver package attached to this profile. For ZIP or CAB downloads, use Extract Driver Archive in Drivers. EXE installers need trusted vendor extraction first; review the prepared package in Boot Profiles before saving.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func planSection(_ plan: WindowsServicingPlanReview) -> some View {
        Section("3. Review the preparation plan") {
            LabeledContent("Target", value: "\(plan.manifest.target.imageName) · \(plan.manifest.target.architecture.rawValue)")
            LabeledContent("Setup build", value: "\(plan.manifest.target.build).\(plan.manifest.target.servicingBuild)")
            LabeledContent("WIM image index", value: String(plan.manifest.target.index))
            LabeledContent("Driver packages", value: String(plan.manifest.packages.count))
            ForEach(plan.manifest.packages, id: \.id) { package in
                VStack(alignment: .leading, spacing: 4) {
                    Text(package.inf.relativePath).font(.body.weight(.medium))
                    Text("\(package.provider) · \(package.provenance) · \(package.license)")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Hardware IDs: \(package.hardwareIDs.joined(separator: ", "))")
                        .font(.caption).textSelection(.enabled)
                    digest("Driver package SHA-256", package.closureSHA256)
                }
            }
            DisclosureGroup("Source verification details") {
                digest("Manifest SHA-256", plan.manifestSHA256)
                digest("Input WIM SHA-256", plan.manifest.input.sha256)
                digest("Imported inventory SHA-256", plan.manifest.scope.hardwareEvidenceSHA256)
                LabeledContent("Catalog revision", value: String(plan.manifest.scope.catalogRevision))
            }
            Text("The signed worker record verifies preparation. It does not confirm that this image boots or installs successfully on the target PC.")
                .font(.caption).foregroundStyle(.secondary)
            let availability = workflow.availability(for: .start(plan.id, plan.manifestSHA256))
            Button("Review and Start Preparation…") {
                confirmation = .start(plan.id, plan.manifestSHA256); isShowingConfirmation = true
            }.disabled(!availability.isEnabled).help(availability.help)
                .accessibilityIdentifier("drivers.windowsPreparation.start")
        }
    }

    private var candidateSection: some View {
        Section("4. Review prepared copies") {
            if workflow.status?.candidates.isEmpty != false {
                Text("No prepared copies yet. Your original image and saved profiles are unchanged.")
                    .foregroundStyle(.secondary)
            }
            ForEach(workflow.status?.candidates ?? []) { candidate in
                VStack(alignment: .leading, spacing: 6) {
                    Label("Needs boot testing", systemImage: "checklist")
                        .font(.body.weight(.semibold))
                    Text("\(candidate.manifest.target.imageName) · \(ByteCountFormatter.string(fromByteCount: candidate.output.byteCount, countStyle: .file))")
                        .font(.caption).foregroundStyle(.secondary)
                    digest("Derived WIM SHA-256", candidate.output.sha256)
                    DisclosureGroup("Servicing receipt") {
                        digest("Manifest SHA-256", candidate.receipt.challenge.manifestSHA256)
                        digest("Worker receipt SHA-256", candidate.receiptSHA256)
                        digest("Worker public key SHA-256", candidate.workerPublicKeySHA256)
                    }
                    let testAvailability = workflow.qualificationAvailability(for: candidate)
                    Button("Test Prepared Copy…", systemImage: "network") {
                        confirmation = .testCandidate(candidate); isShowingConfirmation = true
                    }.disabled(!testAvailability.isEnabled).help(testAvailability.help)
                        .accessibilityIdentifier("drivers.windowsPreparation.test.\(candidate.id.uuidString)")
                    if !testAvailability.isEnabled { Text(testAvailability.help).font(.caption).foregroundStyle(.secondary) }
                    HStack {
                        actionButton("Show Prepared WIM", action: .revealCandidate(candidate.id, candidate.output.sha256), identifier: "reveal.\(candidate.id.uuidString)")
                        let availability = workflow.availability(for: .discardCandidate(candidate.id, candidate.output.sha256))
                        Button("Discard Prepared Copy…", role: .destructive) {
                            confirmation = .discard(candidate.id, candidate.output.sha256); isShowingConfirmation = true
                        }.disabled(!availability.isEnabled).help(availability.help)
                            .accessibilityIdentifier("drivers.windowsPreparation.discard.\(candidate.id.uuidString)")
                    }
                }.padding(.vertical, 5)
            }
            Text("Prepared copies stay separate from your live boot menu. Review and test them before deployment.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func fileRow(_ title: String, kind: StudioWindowsServicingFileKind) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer()
                Button(workflow.file(kind) == nil ? "Choose File…" : "Choose Another…") { chooseFile(kind) }
                    .disabled(!workflow.fileSelectionAvailability(for: kind).isEnabled)
                    .accessibilityIdentifier("drivers.windowsPreparation.file.\(kind.rawValue)")
            }
            if let file = workflow.file(kind) {
                Text(file.url.lastPathComponent).font(.caption).textSelection(.enabled)
                ForEach(Array(file.summary.enumerated()), id: \.offset) { _, line in
                    Text(line).font(.caption).foregroundStyle(.secondary)
                }
                DisclosureGroup("File digest") { digest("SHA-256", file.sha256) }
            } else {
                Text("No file selected.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func actionButton(_ title: String, action: StudioWindowsServicingAction, identifier: String) -> some View {
        let availability = workflow.availability(for: action)
        return Button(title) { workflow.start(action) }
            .disabled(!availability.isEnabled).help(availability.help)
            .accessibilityIdentifier("drivers.windowsPreparation.\(identifier)")
    }

    private func digest(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chooseFile(_ kind: StudioWindowsServicingFileKind) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true; panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false; panel.resolvesAliases = false
        panel.allowedContentTypes = [.compatibilityPolicy, .hardwareInventory].contains(kind) ? [.json] : [.data]
        panel.prompt = "Review File"
        if panel.runModal() == .OK, let url = panel.url {
            // Acquire the picker grant synchronously before scheduling any task.
            let grant = StudioWindowsServicingSourceGrant(url: url)
            workflow.start(.readFile(grant, kind))
        }
    }

    private func phaseTitle(_ phase: WindowsServicingOperationReview.Phase) -> String {
        switch phase {
        case .preparing: "Verifying sources"
        case .servicing: "Preparing on the worker"
        case .cancelling: "Waiting for cancellation and cleanup"
        case .cleanupRequired: "Check worker cleanup"
        case .completed: "Prepared copy ready for review"
        case .failed: "Preparation failed"
        }
    }
}
