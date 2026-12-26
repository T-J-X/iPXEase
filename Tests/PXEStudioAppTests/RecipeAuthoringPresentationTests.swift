import Foundation
import Darwin
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Recipe authoring presentation and file boundaries")
@MainActor
struct RecipeAuthoringPresentationTests {
    @Test("every edit invalidates the materialized preview and prevents stale export")
    func editsInvalidateReview() throws {
        let model = StudioRecipeAuthoringModel()
        try model.validate(appVersion: SemanticVersion("0.1.0")!)
        #expect(model.candidate != nil)
        #expect(try model.reviewData().isEmpty == false)
        model.fields.kernelPath = "new/vmlinuz"
        #expect(model.candidate == nil)
        #expect(model.isModified)
        #expect(throws: LocalRecipeAuthoringError.self) { try model.reviewData() }
        try model.validate(appVersion: SemanticVersion("0.1.0")!)
        #expect(model.candidate?.preview.contains("new/vmlinuz") == true)
    }

    @Test("draft round trip retains exact choices; rejected input preserves unsaved work")
    func draftRoundTrip() throws {
        let model = StudioRecipeAuthoringModel()
        model.fields.menuTitle = "My custom installer"
        model.fields.options = [.quiet, .dhcp]
        let saved = try model.draftData()
        let reopened = StudioRecipeAuthoringModel()
        try reopened.openDraft(saved)
        #expect(reopened.fields == model.fields)
        #expect(!reopened.isModified)
        reopened.fields.menuTitle = "Unsaved title"
        let before = reopened.fields
        #expect(throws: (any Error).self) { try reopened.openDraft(Data("{}".utf8)) }
        #expect(reopened.fields == before)
        #expect(reopened.isModified)
    }

    @Test("invalid source paths explain the next useful correction")
    func invalidPathExplainsCorrection() {
        let model = StudioRecipeAuthoringModel()
        model.report(ContentPathError.absolute("/source/vmlinuz"))
        #expect(model.failure?.contains("Absolute content paths are not allowed") == true)
        #expect(model.failure?.contains("relative path inside the ISO") == true)
    }

    @Test("save completion only marks the exported field snapshot as saved")
    func saveTracksExactSnapshot() throws {
        let model = StudioRecipeAuthoringModel()
        model.fields.menuTitle = "Exported title"
        let exported = model.fields
        model.fields.menuTitle = "Newer edit"
        model.didSaveDraft(fields: exported)
        #expect(model.isModified)
        #expect(model.fields.menuTitle == "Newer edit")
        model.didSaveDraft(fields: model.fields)
        #expect(!model.isModified)
    }

    @Test("successful save and review export clear a previous destination failure")
    func successfulRetryClearsFailure() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let occupied = root.appendingPathComponent("existing.json")
        let original = Data("existing user file".utf8)
        try original.write(to: occupied)
        let model = StudioRecipeAuthoringModel()
        let draft = try model.draftData()
        do { try StudioRecipeAuthoringFiles.export(draft, to: occupied) }
        catch { model.report(error) }
        #expect(model.failure != nil)
        try StudioRecipeAuthoringFiles.export(draft, to: root.appendingPathComponent("draft.json"))
        model.didSaveDraft(fields: model.fields)
        #expect(model.failure == nil)
        #expect(model.notice?.contains("Draft saved") == true)
        try model.validate(appVersion: SemanticVersion("0.1.0")!)
        let review = try model.reviewData()
        do { try StudioRecipeAuthoringFiles.export(review, to: occupied) }
        catch { model.report(error) }
        #expect(model.failure != nil)
        #expect(model.notice == nil)
        try StudioRecipeAuthoringFiles.export(review, to: root.appendingPathComponent("review.json"))
        model.didExportReview()
        #expect(model.failure == nil)
        #expect(model.notice?.contains("Unsigned review exported") == true)
        #expect(try Data(contentsOf: occupied) == original)
    }

    @Test("exports preserve existing source bytes and reject a symlink destination")
    func exportBoundaries() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("original.json")
        let data = Data("original user data".utf8)
        try data.write(to: original)
        let alias = root.appendingPathComponent("alias.json")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: original)
        #expect(throws: LocalRecipeAuthoringError.self) { try StudioRecipeAuthoringFiles.export(Data("changed".utf8), to: original) }
        #expect(throws: LocalRecipeAuthoringError.self) { try StudioRecipeAuthoringFiles.export(Data("changed".utf8), to: alias) }
        #expect(try Data(contentsOf: original) == data)
        let fresh = root.appendingPathComponent("new.json")
        try StudioRecipeAuthoringFiles.export(data, to: fresh)
        #expect(try Data(contentsOf: fresh) == data)
    }

    @Test("draft reads reject oversized files, symlinks, symlink folders and FIFOs")
    func readBoundaries() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let draft = root.appendingPathComponent("draft.json")
        let data = try StudioRecipeAuthoringModel().draftData()
        try data.write(to: draft)
        #expect(try StudioRecipeAuthoringFiles.readDraft(at: draft) == data)
        let large = root.appendingPathComponent("large.json")
        try Data(repeating: 32, count: CustomRecipeDraft.maximumEncodedBytes + 1).write(to: large)
        #expect(throws: LocalRecipeAuthoringError.self) { try StudioRecipeAuthoringFiles.readDraft(at: large) }
        let alias = root.appendingPathComponent("alias.json")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: draft)
        #expect(throws: LocalRecipeAuthoringError.self) { try StudioRecipeAuthoringFiles.readDraft(at: alias) }
        let directoryAlias = root.appendingPathComponent("folder-alias")
        try FileManager.default.createSymbolicLink(at: directoryAlias, withDestinationURL: root)
        #expect(throws: LocalRecipeAuthoringError.self) {
            try StudioRecipeAuthoringFiles.readDraft(at: directoryAlias.appendingPathComponent("draft.json"))
        }
        let fifo = root.appendingPathComponent("pipe.json")
        let created = mkfifo(fifo.path, 0o600)
        #expect(created == 0)
        #expect(throws: LocalRecipeAuthoringError.self) { try StudioRecipeAuthoringFiles.readDraft(at: fifo) }
    }

    private func temporaryDirectory() throws -> URL {
        // Foundation can retain the /var spelling of the temporary directory.
        // The production reader intentionally rejects that symlink component;
        // materialize this controlled fixture beneath the POSIX physical parent.
        let resolved = realpath(FileManager.default.temporaryDirectory.path, nil)
        let physicalParent = try #require(resolved)
        defer { free(physicalParent) }
        let root = URL(fileURLWithPath: String(cString: physicalParent), isDirectory: true)
            .appendingPathComponent("recipe-authoring-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        return root
    }
}
