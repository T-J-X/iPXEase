import AppKit
import PXEServiceKit
import SwiftUI
import UniformTypeIdentifiers

struct StudioWindowsDriverArchiveExtractionView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var workflow: StudioWindowsServicingWorkflow
    @State private var format: WindowsDriverArchiveFormat = .zip
    @State private var isShowingWorkerSetup = false
    @State private var isShowingConfirmation = false
    @State private var confirmation: Confirmation?
    @State private var selectedINF: [UUID: String] = [:]
    @State private var selectedProfileID: UUID?

    private enum Confirmation {
        case start(UUID, String)
        case adopt(UUID, String)
        case discard(UUID, String)
        var title: String {
            switch self {
            case .start: "Extract the reviewed driver archive?"
            case .adopt: "Add this extracted source to Drivers?"
            case .discard: "Discard this extracted source?"
            }
        }
        var detail: String {
            switch self {
            case .start: "Send a read-only copy to the saved Windows worker for extraction and driver inventory. Your original archive stays intact. Windows signatures and device compatibility still need checking."
            case .adopt: "Add these extracted files to Drivers for review. This does not attach them to a profile or enable it, and does not establish driver trust."
            case .discard: "Remove this extracted source and its extraction record. Your original archive and separately imported profile packages stay intact."
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Extract Driver Archive").font(.title2.weight(.semibold))
                    Text("Extract a ZIP or CAB download, review its drivers and choose a package for a boot profile.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }.disabled(workflow.isBusy)
                    .accessibilityIdentifier("drivers.archiveExtraction.done")
            }.padding()
            Form {
                statusSection
                sourceSection
                if let plan = workflow.archivePlan { planSection(plan) }
                extractedSourcesSection
            }.formStyle(.grouped)
        }
        .frame(minWidth: 640, idealWidth: 760, minHeight: 420, idealHeight: 520, maxHeight: 560)
        .accessibilityIdentifier("drivers.archiveExtraction.sheet")
        .confirmationDialog(confirmation?.title ?? "Review extraction", isPresented: $isShowingConfirmation) {
            switch confirmation {
            case .start(let id, let digest): Button("Start Reviewed Extraction") { workflow.start(.startDriverArchive(id, digest)); confirmation = nil }
            case .adopt(let id, let digest): Button("Add to Drivers Inventory") { workflow.start(.adoptExtractedSource(id, digest)); confirmation = nil }
            case .discard(let id, let digest): Button("Discard Extracted Source", role: .destructive) { workflow.start(.discardExtractedSource(id, digest)); confirmation = nil }
            case nil: EmptyView()
            }
            Button("Cancel", role: .cancel) { confirmation = nil }
        } message: { Text(confirmation?.detail ?? "") }
        .sheet(isPresented: $isShowingWorkerSetup) { StudioWindowsServicingView(workflow: workflow) }
        .task {
            while !Task.isCancelled {
                await workflow.refreshStatus()
                do { try await Task.sleep(for: .seconds(2)) } catch { break }
            }
        }
        .onDisappear { workflow.cancel() }
    }

    private var statusSection: some View {
        Section("Current operation") {
            if let failure = workflow.failure {
                Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.orange).textSelection(.enabled)
                    .accessibilityIdentifier("drivers.archiveExtraction.failure")
            }
            if let notice = workflow.notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
            if workflow.isBusy {
                HStack { ProgressView().controlSize(.small); Text(workflow.activeActionLabel ?? "Waiting for cancellation and cleanup…") }
            }
            if let operation = workflow.status?.operation {
                Text(operation.message ?? operation.phase.rawValue).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("Refresh Status") { Task { await workflow.refreshStatus() } }.disabled(workflow.isRefreshing)
                if workflow.isBusy || (workflow.status?.isBusy == true && !workflow.needsCleanup) {
                    Button(workflow.isCancelling ? "Cancellation Requested" : "Cancel", role: .cancel) { workflow.cancel() }
                        .disabled(workflow.isCancelling).accessibilityIdentifier("drivers.archiveExtraction.cancel")
                }
                if workflow.needsCleanup { actionButton("Check Worker Cleanup", .reconcile, "reconcile") }
            }
            if workflow.needsCleanup {
                Text("Check worker cleanup before extracting again. If worker verification failed, use Worker Setup to review corrected inputs, then return here to check cleanup.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var sourceSection: some View {
        Section("1. Select a source archive") {
            HStack {
                Text(workflow.status?.enrollment.map { "Enrolled worker: " + $0.hostAlias } ?? "A reviewed Windows worker is required.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Worker Setup…") { isShowingWorkerSetup = true }.disabled(workflow.isBusy)
                    .accessibilityIdentifier("drivers.archiveExtraction.workerSetup")
            }
            Picker("Archive format", selection: $format) {
                Text("ZIP").tag(WindowsDriverArchiveFormat.zip)
                Text("CAB").tag(WindowsDriverArchiveFormat.cab)
            }.disabled(workflow.isBusy)
            Button("Choose Driver Archive…", systemImage: "folder") { chooseArchive() }
                .disabled(!workflow.fileSelectionAvailability(for: .hardwareInventory).isEnabled)
                .accessibilityIdentifier("drivers.archiveExtraction.choose")
            if let archive = workflow.driverArchive {
                Text(archive.url.lastPathComponent).textSelection(.enabled)
                Text("\(archive.format.rawValue.uppercased()) · \(ByteCountFormatter.string(fromByteCount: archive.byteCount, countStyle: .file))")
                    .font(.caption).foregroundStyle(.secondary)
                digest("Archive SHA-256", archive.sha256)
            }
            Text("ZIP and single-cabinet CAB only. Executable installers, encrypted or multipart archives and ZIP64 are unsupported. Use trusted vendor extraction for EXE installers, then inspect the prepared folder in Drivers.")
                .font(.caption).foregroundStyle(.secondary)
            actionButton("Prepare Extraction Plan", .prepareDriverArchive, "prepare")
            let availability = workflow.availability(for: .prepareDriverArchive)
            if !availability.isEnabled { Text(availability.help).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func planSection(_ plan: WindowsDriverArchivePlanReview) -> some View {
        Section("2. Review before extraction") {
            LabeledContent("Source", value: plan.sourceFilename)
            LabeledContent("Format", value: plan.request.format.rawValue.uppercased())
            LabeledContent("Maximum files", value: String(plan.request.maximumFiles))
            LabeledContent("Maximum expanded size", value: ByteCountFormatter.string(fromByteCount: plan.request.maximumExpandedBytes, countStyle: .file))
            LabeledContent("Maximum file size", value: ByteCountFormatter.string(fromByteCount: plan.request.maximumFileBytes, countStyle: .file))
            LabeledContent("Maximum expansion ratio", value: String(plan.request.maximumCompressionRatio) + ":1")
            digest("Request SHA-256", plan.requestSHA256)
            Text("The worker must match your reviewed tool versions and have a 10 GiB storage reserve. IPXease verifies its signed inventory and the extracted files before presenting them for review.")
                .font(.caption).foregroundStyle(.secondary)
            let availability = workflow.availability(for: .startDriverArchive(plan.id, plan.requestSHA256))
            Button("Review and Start Extraction…") { confirmation = .start(plan.id, plan.requestSHA256); isShowingConfirmation = true }
                .disabled(!availability.isEnabled).help(availability.help)
                .accessibilityIdentifier("drivers.archiveExtraction.start")
        }
    }

    private var extractedSourcesSection: some View {
        Section("3. Review extracted sources") {
            if workflow.status?.extractedSources.isEmpty != false { Text("No extracted sources yet.").foregroundStyle(.secondary) }
            ForEach(workflow.status?.extractedSources ?? []) { source in
                VStack(alignment: .leading, spacing: 8) {
                    Text("\(source.request.format.rawValue.uppercased()) source · \(source.result.files.count) files")
                        .font(.body.weight(.semibold))
                    Text("\(source.result.inventory.packages.count) resolved package(s), \(source.result.inventory.unresolved.count) requiring further review. Extraction is separate from Windows signature and device checks.")
                        .font(.caption).foregroundStyle(.secondary)
                    digest("Extraction receipt SHA-256", source.receiptSHA256)
                    HStack {
                        let add = workflow.availability(for: .adoptExtractedSource(source.id, source.receiptSHA256))
                        Button("Add to Drivers Inventory…") { confirmation = .adopt(source.id, source.receiptSHA256); isShowingConfirmation = true }
                            .disabled(!add.isEnabled).help(add.help)
                            .accessibilityIdentifier("drivers.archiveExtraction.adopt.\(source.id.uuidString)")
                        let discard = workflow.availability(for: .discardExtractedSource(source.id, source.receiptSHA256))
                        Button("Discard Source…", role: .destructive) { confirmation = .discard(source.id, source.receiptSHA256); isShowingConfirmation = true }
                            .disabled(!discard.isEnabled).help(discard.help)
                    }
                    if !source.result.inventory.packages.isEmpty {
                        Picker("Resolved INF package", selection: Binding(
                            get: { selectedINF[source.id] ?? "" }, set: { selectedINF[source.id] = $0 })) {
                            Text("Choose a package").tag("")
                            ForEach(source.result.inventory.packages, id: \.inf.relativePath) { Text($0.inf.relativePath).tag($0.inf.relativePath) }
                        }.disabled(workflow.isBusy)
                        if let inf = selectedINF[source.id], !inf.isEmpty {
                            actionButton("Prepare Selected Package", .prepareExtractedPackage(source.id, source.receiptSHA256, inf), "package.\(source.id.uuidString)")
                        }
                        Text("Choose one INF package whose catalog and required files are in the same folder: up to 16 files, 16 MiB per file and 32 MiB total. Other packages remain in the inventory; Prepare Selected Package explains anything that prevents attachment.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !source.result.inventory.unresolved.isEmpty {
                        DisclosureGroup("Packages requiring review") {
                            ScrollView { LazyVStack(alignment: .leading, spacing: 8) {
                                ForEach(source.result.inventory.unresolved, id: \.infRelativePath) { item in
                                    Text(item.infRelativePath).font(.caption.weight(.semibold))
                                    Text(item.reason).font(.caption).foregroundStyle(.secondary)
                                }
                            }}.frame(maxHeight: 160)
                        }
                    }
                }.padding(.vertical, 5)
            }
            if let prepared = workflow.preparedExtractedPackage,
               let source = workflow.extractedSource(id: prepared.source.id, receiptSHA256: prepared.source.receiptSHA256),
               StudioExtractedDriverPackageSelection.matches(source, prepared.source) {
                Text("Prepared package: \(prepared.infRelativePath)").font(.body.weight(.semibold))
                Picker("Review in boot profile", selection: $selectedProfileID) {
                    Text("Choose a Windows profile").tag(UUID?.none)
                    ForEach(workflow.profileAttachmentChoices) { Text($0.name).tag(Optional($0.id)) }
                }.disabled(workflow.isBusy)
                Button("Open Profile for Package Review…") {
                    if let id = selectedProfileID, workflow.stageExtractedPackage(profileID: id) { dismiss() }
                }.disabled(workflow.isBusy || selectedProfileID == nil)
                    .accessibilityIdentifier("drivers.archiveExtraction.reviewProfile")
                Text("Edit the selected profile and choose Review Prepared Driver Package. Review the draft, then Save it. Enable remains a separate action.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func actionButton(_ title: String, _ action: StudioWindowsServicingAction, _ id: String) -> some View {
        let availability = workflow.availability(for: action)
        return Button(title) { workflow.start(action) }.disabled(!availability.isEnabled).help(availability.help)
            .accessibilityIdentifier("drivers.archiveExtraction." + id)
    }
    private func digest(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(.caption, design: .monospaced)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func chooseArchive() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true; panel.canChooseDirectories = false; panel.allowsMultipleSelection = false; panel.resolvesAliases = false
        panel.allowedContentTypes = [UTType(filenameExtension: format.rawValue) ?? .data]
        if panel.runModal() == .OK, let url = panel.url {
            let grant = StudioWindowsServicingSourceGrant(url: url)
            workflow.start(.reviewDriverArchive(grant, format))
        }
    }
}
