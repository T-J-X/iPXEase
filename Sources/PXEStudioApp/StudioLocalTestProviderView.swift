import AppKit
import Foundation
import Observation
import PXECore
import PXEServiceKit
import SwiftUI

@MainActor @Observable
final class StudioLocalTestProviderWorkflow {
    var executableURL: URL?
    var includeBIOS = true
    var includeUEFI = true
    var biosURL: URL?
    var biosROMURL: URL?
    var uefiCodeURL: URL?
    var uefiVariablesURL: URL?
    var uefiROMURL: URL?
    var matchingUEFIPairReviewed = false
    private(set) var review: LocalTestClientProviderReview?
    private(set) var isBusy = false
    private(set) var message: String?
    private(set) var failure: String?
    @ObservationIgnored private let registration: LocalTestClientProviderRegistration
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var requestID: UUID?

    init(registration: LocalTestClientProviderRegistration) {
        self.registration = registration
        // Suggestions only: selecting/reviewing still requires an explicit action.
        for prefix in ["/opt/homebrew", "/usr/local"] {
            let executable = URL(fileURLWithPath: prefix + "/bin/qemu-system-x86_64")
            guard FileManager.default.fileExists(atPath: executable.path) else { continue }
            executableURL = executable
            func existing(_ name: String) -> URL? {
                let url = URL(fileURLWithPath: prefix + "/share/qemu/" + name)
                return FileManager.default.fileExists(atPath: url.path) ? url : nil
            }
            biosURL = existing("bios-256k.bin"); biosROMURL = existing("pxe-e1000.rom")
            uefiCodeURL = existing("edk2-x86_64-code.fd")
            uefiVariablesURL = existing("edk2-i386-vars.fd")
            uefiROMURL = existing("efi-e1000e.rom")
            break
        }
    }

    var canInspect: Bool {
        !isBusy && executableURL != nil && (includeBIOS || includeUEFI)
            && (!includeBIOS || (biosURL != nil && biosROMURL != nil))
            && (!includeUEFI || (uefiCodeURL != nil && uefiVariablesURL != nil && uefiROMURL != nil && matchingUEFIPairReviewed))
    }

    func chooseFile(_ keyPath: ReferenceWritableKeyPath<StudioLocalTestProviderWorkflow, URL?>) {
        guard !isBusy else { return }
        let picker = NSOpenPanel()
        picker.canChooseFiles = true; picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        picker.prompt = "Choose"
        if picker.runModal() == .OK, let url = picker.url {
            self[keyPath: keyPath] = url
            review = nil; message = nil; failure = nil
            if keyPath == \.uefiCodeURL || keyPath == \.uefiVariablesURL { matchingUEFIPairReviewed = false }
        }
    }

    func invalidateReview() { if !isBusy { review = nil; message = nil } }

    func inspect() {
        guard canInspect, let executableURL else { return }
        var firmware: [LocalTestClientProviderFirmwareSelection] = []
        if includeBIOS, let biosURL, let biosROMURL {
            firmware.append(.init(firmware: .legacyBIOS, networkROMURL: biosROMURL, biosURL: biosURL))
        }
        if includeUEFI, let uefiCodeURL, let uefiVariablesURL, let uefiROMURL {
            firmware.append(.init(firmware: .uefiX64, networkROMURL: uefiROMURL,
                uefiCodeURL: uefiCodeURL, uefiVariablesTemplateURL: uefiVariablesURL,
                matchingPairIdentity: "Operator-reviewed matching CODE/VARS package: \(uefiCodeURL.lastPathComponent) + \(uefiVariablesURL.lastPathComponent)"))
        }
        let id = UUID()
        requestID = id; isBusy = true; review = nil; message = nil; failure = nil
        let registration = self.registration
        operation = Task { [weak self] in
            defer { self?.finished(id) }
            do {
                let result = try await registration.inspect(request: .init(executableURL: executableURL, firmware: firmware))
                try Task.checkCancellation()
                guard let self, self.requestID == id else { return }
                self.review = result
                self.message = "Review the selected provider below, then register these exact files."
            } catch is CancellationError { }
            catch { if self?.requestID == id { self?.failure = error.localizedDescription } }
        }
    }

    func confirm(onRegistered: @escaping @MainActor () async -> Void) {
        guard !isBusy, let review else { return }
        let id = UUID()
        requestID = id; isBusy = true; failure = nil
        let registration = self.registration
        operation = Task { [weak self] in
            defer { self?.finished(id) }
            do {
                _ = try await registration.confirm(review: review)
                try Task.checkCancellation()
                guard self?.requestID == id else { return }
                self?.review = nil
                self?.message = "Provider registered. IPXease will recheck these files before each launch."
                await onRegistered()
            } catch is CancellationError { }
            catch { if self?.requestID == id { self?.failure = error.localizedDescription } }
        }
    }

    func cancel() {
        requestID = nil; operation?.cancel(); review = nil
        // Admission is retained until inspection's physical child has exited.
        if isBusy { message = "Cancelling provider inspection…" }
    }
    private func finished(_ id: UUID) {
        operation = nil; isBusy = false
        if requestID == id { requestID = nil }
    }
}

struct StudioLocalTestProviderView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var workflow: StudioLocalTestProviderWorkflow
    let onRegistered: @MainActor () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Set Up Local Test Boot").font(.title2.weight(.semibold))
            Text("Choose your installed QEMU 11.1.2 and firmware. Inspection checks the version, code identity, linked libraries and exact file hashes. It does not start a virtual machine or PXE.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Form {
                fileRow("QEMU x86-64 executable", url: workflow.executableURL) { workflow.chooseFile(\.executableURL) }
                Toggle("Legacy BIOS", isOn: $workflow.includeBIOS).onChange(of: workflow.includeBIOS) { workflow.invalidateReview() }
                if workflow.includeBIOS {
                    fileRow("SeaBIOS firmware", url: workflow.biosURL) { workflow.chooseFile(\.biosURL) }
                    fileRow("BIOS network ROM", url: workflow.biosROMURL) { workflow.chooseFile(\.biosROMURL) }
                }
                Toggle("UEFI x64", isOn: $workflow.includeUEFI).onChange(of: workflow.includeUEFI) { workflow.invalidateReview() }
                if workflow.includeUEFI {
                    fileRow("UEFI CODE", url: workflow.uefiCodeURL) { workflow.chooseFile(\.uefiCodeURL) }
                    fileRow("Matching UEFI VARS", url: workflow.uefiVariablesURL) { workflow.chooseFile(\.uefiVariablesURL) }
                    fileRow("UEFI network ROM", url: workflow.uefiROMURL) { workflow.chooseFile(\.uefiROMURL) }
                    Toggle("CODE and VARS come from a matching firmware package", isOn: $workflow.matchingUEFIPairReviewed)
                        .onChange(of: workflow.matchingUEFIPairReviewed) { workflow.invalidateReview() }
                }
                if let review = workflow.review {
                    LabeledContent("Version", value: review.manifest.version)
                    LabeledContent("Machine", value: review.manifest.machine)
                    LabeledContent("Architecture", value: review.manifest.hostArchitecture)
                    LabeledContent("Linked libraries", value: String(review.manifest.libraries.count))
                    LabeledContent("Review identity") {
                        Text(review.reviewFingerprintSHA256).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            }
            .formStyle(.grouped).disabled(workflow.isBusy)
            if workflow.isBusy { ProgressView(workflow.message ?? "Inspecting selected provider…") }
            if let failure = workflow.failure { Text(failure).foregroundStyle(.red).textSelection(.enabled) }
            if let message = workflow.message, !workflow.isBusy { Text(message).foregroundStyle(.secondary) }
            Text("Provider registration records local setup. Media qualification, physical hardware and Secure Boot results stay separate.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Button(workflow.isBusy ? "Cancel Inspection" : "Close", role: .cancel) {
                    workflow.cancel()
                    if !workflow.isBusy { dismiss() }
                }
                Spacer()
                Button("Inspect Selected Files") { workflow.inspect() }.disabled(!workflow.canInspect)
                Button("Register Reviewed Provider") { workflow.confirm(onRegistered: onRegistered) }
                    .buttonStyle(.borderedProminent).disabled(workflow.review == nil || workflow.isBusy)
            }
        }
        .padding(24).frame(minWidth: 580, minHeight: 600)
        .onDisappear { workflow.cancel() }
        .accessibilityIdentifier("localTestProvider.setup")
    }

    private func fileRow(_ title: String, url: URL?, choose: @escaping () -> Void) -> some View {
        LabeledContent(title) {
            HStack {
                Text(url?.lastPathComponent ?? "Choose a file").lineLimit(1).help(url?.path ?? title)
                Button("Choose…", action: choose)
            }
        }
    }
}
