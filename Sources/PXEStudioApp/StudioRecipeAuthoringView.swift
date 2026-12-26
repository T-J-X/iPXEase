import AppKit
import Darwin
import Observation
import PXECore
import SwiftUI
import UniformTypeIdentifiers

struct StudioRecipeAuthoringFields: Equatable {
    var packSlug = "my-linux"
    var version = "1.0.0"
    var menuTitle = "My Linux installer"
    var family: OperatingSystemFamily = .debian
    var legacyBIOS = true
    var uefiX64 = true
    var exactVolumeLabel = "MY_LINUX_INSTALLER"
    var exactRelease = "1.0"
    var kernelPath = "local/vmlinuz"
    var initrdPath = "local/initrd.img"
    var options: Set<LocalLinuxKernelOption> = [.dhcp]
    var isoSourceArgument: LocalLinuxISOSourceArgument = .url
    var releaseNotes = "Experimental local Linux recipe."

    init() {}

    init(_ draft: CustomRecipeDraft) {
        packSlug = draft.packSlug
        version = draft.version.description
        menuTitle = draft.menuTitle
        family = draft.family
        legacyBIOS = draft.firmware.contains(.legacyBIOS)
        uefiX64 = draft.firmware.contains(.uefiX64)
        exactVolumeLabel = draft.exactVolumeLabel
        exactRelease = draft.exactRelease
        kernelPath = draft.kernelPath.rawValue
        initrdPath = draft.initrdPaths.first?.rawValue ?? ""
        options = Set(draft.options)
        isoSourceArgument = draft.isoSourceArgument
        releaseNotes = draft.releaseNotes
    }

    subscript(option option: LocalLinuxKernelOption) -> Bool {
        get { options.contains(option) }
        set { if newValue { options.insert(option) } else { options.remove(option) } }
    }

    func materialize() throws -> CustomRecipeDraft {
        guard let version = SemanticVersion(version) else {
            throw LocalRecipeAuthoringError.invalidDraft("Enter a semantic version such as 1.0.0.")
        }
        let draft = CustomRecipeDraft(
            packSlug: packSlug, version: version, menuTitle: menuTitle, family: family,
            firmware: FirmwareMode.allCases.filter { $0 == .legacyBIOS ? legacyBIOS : uefiX64 },
            exactVolumeLabel: exactVolumeLabel, exactRelease: exactRelease,
            kernelPath: try ManagedRelativePath(kernelPath), initrdPaths: [try ManagedRelativePath(initrdPath)],
            options: LocalLinuxKernelOption.allCases.filter(options.contains),
            isoSourceArgument: isoSourceArgument, releaseNotes: releaseNotes
        )
        try draft.validate()
        return draft
    }
}

@MainActor
@Observable
final class StudioRecipeAuthoringModel {
    var fields = StudioRecipeAuthoringFields() {
        didSet {
            guard fields != oldValue else { return }
            candidate = nil
            notice = nil
            failure = nil
        }
    }
    private(set) var candidate: LocalRecipeCandidate?
    private(set) var savedFields = StudioRecipeAuthoringFields()
    var notice: String?
    var failure: String?
    var isModified: Bool { fields != savedFields }

    func newDraft() {
        fields = .init()
        candidate = nil
        savedFields = fields
        notice = "New draft. Replace the example ISO label and paths with your media's exact values."
        failure = nil
    }

    func openDraft(_ data: Data) throws {
        // Decode and validate before replacing any existing edits.
        let draft = try CustomRecipeDraft.decode(data)
        fields = .init(draft)
        candidate = nil
        savedFields = fields
        notice = "Draft opened. Validate to generate its current script preview."
        failure = nil
    }

    func validate(appVersion: SemanticVersion, createdAt: Date = .now) throws {
        candidate = nil
        notice = nil
        failure = nil
        candidate = try LocalRecipeAuthoringCompiler.prepare(
            fields.materialize(), createdAt: createdAt, context: .init(appVersion: appVersion)
        )
        notice = "Declarative checks passed. The recipe remains experimental and cannot appear in client menus."
    }

    func draftData() throws -> Data { try CustomRecipeDraft.encode(fields.materialize()) }

    func reviewData() throws -> Data {
        guard let candidate else {
            throw LocalRecipeAuthoringError.invalidDraft("Validate the current draft before exporting its review bundle.")
        }
        return try LocalRecipeReviewBundle(draft: fields.materialize(), candidate: candidate).encode()
    }

    func didSaveDraft(fields exportedFields: StudioRecipeAuthoringFields) {
        savedFields = exportedFields
        failure = nil
        notice = "Draft saved. Open the JSON draft here to continue editing."
    }

    func didExportReview() {
        failure = nil
        notice = "Unsigned review exported. Trusted signing and client qualification are still required before this recipe can be installed and published."
    }

    func report(_ error: any Error) {
        notice = nil
        if case RecipePackError.fixtureFailed = error {
            failure = "This draft conflicts with a bundled detection recipe. Use an exact ISO label and asset layout that identify your custom media without replacing a bundled match."
        } else if let error = error as? ContentPathError {
            failure = error.description + ". Use a relative path inside the ISO."
        } else if let error = error as? RecipePackError {
            failure = error.description
        } else {
            failure = error.localizedDescription
        }
    }
}

/// Signed exports and the ordinary signed-pack picker share one document
/// type/extension. JSON drafts and unsigned reviews retain separate filenames.
enum StudioRecipePackDocument {
    static var contentType: UTType { .pxeRecipePack }
    static func filename(packSlug: String) -> String { packSlug + ".pxerecipepack" }
}

/// Only file-panel-selected documents enter this path. Descriptor-relative
/// traversal rejects symlink components; bounded regular-file reads cannot
/// follow aliases or block on a FIFO. Exports never overwrite an existing file.
enum StudioRecipeAuthoringFiles {
    static func readDraft(at url: URL) throws -> Data {
        try withParent(of: url) { parent, name in
            let descriptor = Darwin.openat(parent, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
            guard descriptor >= 0 else { throw ioError("Open the draft", code: errno) }
            defer { Darwin.close(descriptor) }
            var before = stat()
            guard fstat(descriptor, &before) == 0,
                  before.st_mode & S_IFMT == S_IFREG,
                  before.st_size > 0, before.st_size <= CustomRecipeDraft.maximumEncodedBytes else {
                throw LocalRecipeAuthoringError.invalidDraft("Choose a regular JSON draft file no larger than 64 KiB.")
            }
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4_096)
            while data.count <= CustomRecipeDraft.maximumEncodedBytes {
                let count = buffer.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, $0.count) }
                if count < 0 {
                    if errno == EINTR { continue }
                    throw ioError("Read the draft", code: errno)
                }
                if count == 0 { break }
                data.append(contentsOf: buffer.prefix(count))
            }
            var after = stat()
            guard data.count <= CustomRecipeDraft.maximumEncodedBytes,
                  fstat(descriptor, &after) == 0, after.st_size == before.st_size,
                  after.st_mtimespec.tv_sec == before.st_mtimespec.tv_sec,
                  after.st_mtimespec.tv_nsec == before.st_mtimespec.tv_nsec,
                  after.st_ctimespec.tv_sec == before.st_ctimespec.tv_sec,
                  after.st_ctimespec.tv_nsec == before.st_ctimespec.tv_nsec,
                  data.count == before.st_size else {
                throw LocalRecipeAuthoringError.invalidDraft("The draft changed while it was being read or exceeds 64 KiB. Choose it again.")
            }
            return data
        }
    }

    static func export(_ data: Data, to url: URL) throws {
        guard data.count <= 2 * 1_024 * 1_024 else {
            throw LocalRecipeAuthoringError.invalidDraft("The authoring export exceeds 2 MiB.")
        }
        try withParent(of: url) { parent, name in
            let descriptor = Darwin.openat(parent, name, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
            guard descriptor >= 0 else {
                if errno == EEXIST {
                    throw LocalRecipeAuthoringError.invalidDraft("That file already exists. Choose a new name to preserve the existing file.")
                }
                throw ioError("Create the export", code: errno)
            }
            defer { Darwin.close(descriptor) }
            try data.withUnsafeBytes { buffer in
                var offset = 0
                while offset < buffer.count {
                    let count = Darwin.write(descriptor, buffer.baseAddress!.advanced(by: offset), buffer.count - offset)
                    if count < 0, errno == EINTR { continue }
                    guard count > 0 else { throw ioError("Write the export; the new file may be incomplete", code: errno) }
                    offset += count
                }
            }
            guard fsync(descriptor) == 0 else { throw ioError("Finish the export; the new file may be incomplete", code: errno) }
        }
    }

    private static func withParent<T>(of url: URL, body: (Int32, String) throws -> T) throws -> T {
        guard url.isFileURL, url.path.hasPrefix("/"), !url.path.utf8.contains(0) else {
            throw LocalRecipeAuthoringError.invalidDraft("Choose a local file destination.")
        }
        let components = url.pathComponents.filter { $0 != "/" }
        guard let name = components.last, components.allSatisfy({
            !$0.isEmpty && $0 != "." && $0 != ".." && $0.utf8.count <= 255
        }) else { throw LocalRecipeAuthoringError.invalidDraft("Choose a bounded file name without traversal components.") }
        var parent = Darwin.open("/", O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard parent >= 0 else { throw ioError("Open the destination folder", code: errno) }
        defer { Darwin.close(parent) }
        for component in components.dropLast() {
            let next = Darwin.openat(parent, component, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
            guard next >= 0 else { throw ioError("Open the folder directly rather than through a symbolic link", code: errno) }
            Darwin.close(parent)
            parent = next
        }
        return try body(parent, name)
    }

    private static func ioError(_ action: String, code: Int32) -> LocalRecipeAuthoringError {
        .invalidDraft("\(action): \(String(cString: strerror(code))).")
    }
}

struct StudioRecipeAuthoringView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: StudioRecipeAuthoringModel
    @Bindable var signing: StudioRecipeSigningWorkflow
    @State private var replacement: Replacement?
    @State private var isConfirmingReplacement = false
    private enum Replacement { case new, open }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Linux Recipe Editor").font(.title2.bold())
                    Text("Create an experimental recipe from exact ISO paths.")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
                    .disabled(signing.isBusy)
                    .help("Cancel or finish the owned recipe operation before closing this editor.")
            }
            .padding()
            Form {
                StudioRecipeIdentityFields(fields: $session.fields)
                StudioRecipeBootFields(fields: $session.fields)
                StudioRecipeReviewSection(candidate: session.candidate, notice: session.notice, failure: session.failure)
                StudioRecipeSigningSection(workflow: signing, export: saveSignedArchive)
            }
            .formStyle(.grouped)
            Divider()
            StudioRecipeOutcomeStrip(notice: signing.notice ?? session.notice, failure: signing.failure ?? session.failure)
            Divider()
            HStack {
                Button("New") { requestReplacement(.new) }.disabled(signing.isBusy).accessibilityIdentifier("recipeAuthoring.new")
                Button("Open Draft…") { requestReplacement(.open) }.disabled(signing.isBusy).accessibilityIdentifier("recipeAuthoring.open")
                Button("Save Draft As…") { save(review: false) }.accessibilityIdentifier("recipeAuthoring.save")
                Spacer()
                Button("Validate & Preview") { validate() }.disabled(signing.isBusy).accessibilityIdentifier("recipeAuthoring.validate")
                Button("Export Review…") { save(review: true) }
                    .disabled(session.candidate == nil)
                    .help("Validate the current draft to export an unsigned review bundle.")
                    .accessibilityIdentifier("recipeAuthoring.export")
            }
            .padding()
        }
        .frame(minWidth: 640, idealWidth: 760, minHeight: 420, idealHeight: 520, maxHeight: 560)
        .onDisappear { signing.cancel() }
        .confirmationDialog("Discard unsaved draft changes?", isPresented: $isConfirmingReplacement, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) { performReplacement() }
            Button("Cancel", role: .cancel) { replacement = nil }
        } message: {
            Text("Save the current draft before replacing it if you want to keep these changes.")
        }
    }

    private func requestReplacement(_ action: Replacement) {
        replacement = action
        if session.isModified { isConfirmingReplacement = true } else { performReplacement() }
    }

    private func performReplacement() {
        let action = replacement
        replacement = nil
        switch action {
        case .new: session.newDraft()
        case .open: open()
        case nil: break
        }
    }

    private func validate() {
        do {
            // The SwiftPM development app has no bundle version; this matches
            // ManagedLibrary's recipe API application-version default.
            let version = SemanticVersion(StudioBuildInfo().version) ?? SemanticVersion("0.1.0")!
            try session.validate(appVersion: version)
        } catch { session.report(error) }
    }

    private func saveSignedArchive() {
        do {
            let data = try signing.signedArchiveData()
            let panel = NSSavePanel()
            panel.title = "Export signed experimental recipe"
            panel.message = "This ordinary signed pack contains public metadata and support assets. Export does not approve trust, install, activate or qualify the recipe. Existing files are preserved."
            panel.allowedContentTypes = [StudioRecipePackDocument.contentType]
            panel.nameFieldStringValue = StudioRecipePackDocument.filename(packSlug: session.fields.packSlug)
            panel.begin { response in
                guard response == .OK, let url = panel.url else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do { try StudioRecipeAuthoringFiles.export(data, to: url) }
                catch { session.report(error) }
            }
        } catch { session.report(error) }
    }

    private func open() {
        let panel = NSOpenPanel()
        panel.title = "Open recipe draft"
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = false
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do { try session.openDraft(StudioRecipeAuthoringFiles.readDraft(at: url)) }
            catch { session.report(error) }
        }
    }

    private func save(review: Bool) {
        do {
            let data = try (review ? session.reviewData() : session.draftData())
            let exportedFields = session.fields
            let panel = NSSavePanel()
            panel.title = review ? "Export unsigned recipe review" : "Save recipe draft"
            panel.message = review
                ? "This review contains the draft, canonical manifest, inherited support assets and illustrative script. It is not an installable signed recipe pack."
                : "Save a new JSON file to reopen in the recipe editor. Existing files are preserved."
            panel.allowedContentTypes = [.json]
            panel.nameFieldStringValue = exportedFields.packSlug + (review ? ".recipe-review.json" : ".recipe-draft.json")
            panel.begin { response in
                guard response == .OK, let url = panel.url else { return }
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    try StudioRecipeAuthoringFiles.export(data, to: url)
                    if review { session.didExportReview() }
                    else { session.didSaveDraft(fields: exportedFields) }
                } catch { session.report(error) }
            }
        } catch { session.report(error) }
    }
}

/// Keep command feedback visible while the editable Form scrolls. Its fixed
/// height prevents validation and typing from resizing the input viewport.
/// Long explanations remain selectable in the review section and in Help.
private struct StudioRecipeOutcomeStrip: View {
    let notice: String?
    let failure: String?

    var body: some View {
        let message = failure ?? notice ?? "Validate the draft to generate a script preview. Full validation details appear below the boot inputs."
        HStack(spacing: 8) {
            Image(systemName: failure == nil ? "info.circle" : "exclamationmark.triangle")
                .foregroundStyle(failure == nil ? Color.secondary : StudioPalette.amber)
                .accessibilityHidden(true)
            Text(message)
                .font(.caption)
                .lineLimit(2)
                .help(message)
                .accessibilityLabel(message)
                .accessibilityIdentifier("recipeAuthoring.outcome")
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal)
        .frame(height: 48)
    }
}

private struct StudioRecipeIdentityFields: View {
    @Binding var fields: StudioRecipeAuthoringFields

    var body: some View {
        Section("Recipe identity") {
            TextField("Pack name", text: $fields.packSlug).accessibilityIdentifier("recipeAuthoring.packName")
            TextField("Version", text: $fields.version)
            TextField("Menu title", text: $fields.menuTitle)
            Picker("Linux family", selection: $fields.family) {
                Text("Ubuntu").tag(OperatingSystemFamily.ubuntu)
                Text("Debian").tag(OperatingSystemFamily.debian)
                Text("Fedora").tag(OperatingSystemFamily.fedora)
                Text("Arch Linux").tag(OperatingSystemFamily.archLinux)
            }
            TextField("Exact ISO volume label", text: $fields.exactVolumeLabel)
            TextField("Exact release", text: $fields.exactRelease)
            TextField("Release notes", text: $fields.releaseNotes, axis: .vertical).lineLimit(2...5)
            Text("Use the label and paths from your own media. Example values are placeholders. Drafts stay in this Settings window until it closes; save a draft to retain it between launches.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct StudioRecipeBootFields: View {
    @Binding var fields: StudioRecipeAuthoringFields

    var body: some View {
        Section("Boot inputs") {
            TextField("Kernel path", text: $fields.kernelPath).accessibilityIdentifier("recipeAuthoring.kernel")
            TextField("Initrd path", text: $fields.initrdPath).accessibilityIdentifier("recipeAuthoring.initrd")
            Text("One x86-64 kernel path containing vmlinuz and one initial RAM disk path containing initrd are supported. Paths are relative to the ISO, with exact spelling and no leading slash.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Legacy BIOS", isOn: $fields.legacyBIOS)
            Toggle("UEFI x64", isOn: $fields.uefiX64)
            Picker("Managed ISO argument", selection: $fields.isoSourceArgument) {
                ForEach(LocalLinuxISOSourceArgument.allCases, id: \.self) { argument in
                    Text(argument.rawValue).tag(argument)
                }
            }
            Text("IPXease supplies the managed HTTP ISO address when generating a boot script. Choose the argument your installer supports.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(LocalLinuxKernelOption.allCases, id: \.self) { option in
                Toggle(option.rawValue, isOn: $fields[option: option])
            }
        }
    }
}

private struct StudioRecipeReviewSection: View {
    let candidate: LocalRecipeCandidate?
    let notice: String?
    let failure: String?

    var body: some View {
        Section("Validation and preview") {
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(StudioPalette.amber)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("recipeAuthoring.failure")
            }
            if let notice { Text(notice).accessibilityIdentifier("recipeAuthoring.notice") }
            Text("Validation checks the recipe and bundled detection fixtures. It does not inspect an ISO or prove boot, installation or Secure Boot support. Signing, exact-archive trust, installation and activation use the separate controls below.")
                .font(.caption).foregroundStyle(.secondary)
            if let candidate {
                Text("Illustrative iPXE script").font(.headline)
                Text("192.0.2.1 and the asset identifier below are preview placeholders. The bundled core recipes and their support assets are copied unchanged into the review.")
                    .font(.caption).foregroundStyle(.secondary)
                ScrollView([.horizontal, .vertical]) {
                    Text(candidate.preview)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 180)
                .accessibilityIdentifier("recipeAuthoring.preview")
            } else {
                Text("Validate the draft to see its generated script. Editing any field clears the previous review.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
