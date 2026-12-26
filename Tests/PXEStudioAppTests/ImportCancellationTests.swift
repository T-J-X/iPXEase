import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Import cancellation")
@MainActor
struct ImportCancellationTests {
    @Test("import selects the added ISO even when an existing image sorts first")
    func selectsImportedImage() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let existing = testImage(name: "Alpine", sourceFilename: "alpine.iso")
        let added = testImage(name: "Windows", sourceFilename: "windows.iso")
        service.initialSnapshot.images = [existing]
        var response = service.initialSnapshot
        response.images = [existing, added]
        response.revision = 1
        service.importImageHandler = { _ in response }
        let model = StudioAppModel(service: service)

        model.importImage(at: URL(fileURLWithPath: "/tmp/windows.iso"))
        try await waitUntil { !model.isImporting }

        #expect(model.selectedImageIDs == [added.id])
        #expect(model.presentedError == nil)
    }

    @Test("different ISO bytes with the same basename select the newly admitted identity")
    func selectsNewIdentityWithExistingBasename() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let first = testImage(name: "Existing installer", sourceFilename: "installer.iso")
        var added = testImage(name: "Replacement installer", sourceFilename: "installer.iso")
        added.checksum = String(repeating: "b", count: 64)
        service.initialSnapshot.images = [first]
        var response = service.initialSnapshot
        response.images = [first, added]
        response.revision = 1
        service.importImageHandler = { _ in response }
        let model = StudioAppModel(service: service)

        model.importImage(at: URL(fileURLWithPath: "/tmp/replacement/installer.iso"))
        try await waitUntil { !model.isImporting }

        #expect(model.selectedImageIDs == [added.id])
    }

    @Test("ambiguous concurrent admissions preserve selection instead of guessing from a basename")
    func ambiguousAdmissionsPreserveSelection() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let selected = testImage(name: "Selected installer", sourceFilename: "selected.iso")
        let firstAdded = testImage(name: "First installer", sourceFilename: "installer.iso")
        let secondAdded = testImage(name: "Second installer", sourceFilename: "installer.iso")
        service.initialSnapshot.images = [selected]
        var response = service.initialSnapshot
        response.images = [selected, firstAdded, secondAdded]
        response.revision = 1
        service.importImageHandler = { _ in response }
        let model = StudioAppModel(service: service)

        model.importImage(at: URL(fileURLWithPath: "/tmp/installer.iso"))
        try await waitUntil { !model.isImporting }

        #expect(model.selectedImageIDs == [selected.id])
    }

    @Test("multi-file imports expose batch count and current filename")
    func batchProgress() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var callCount = 0
        service.importImageHandler = { _ in
            callCount += 1
            try await Task.sleep(for: .milliseconds(40))
            return .empty
        }
        let model = StudioAppModel(service: service)
        let first = URL(fileURLWithPath: "/tmp/PXEStudio-batch-first.iso")
        let second = URL(fileURLWithPath: "/tmp/PXEStudio-batch-second.iso")

        model.importImages(at: [first, second])
        try await waitUntil { service.importedURLs.count == 1 }
        #expect(model.importBatchTotal == 2)
        #expect(model.importBatchCurrentFilename == first.lastPathComponent)
        try await waitUntil { service.importedURLs.count == 2 }
        try await waitUntil { !model.isImporting }
        #expect(callCount == 2)
        #expect(model.importBatchTotal == 0)
    }

    @Test("the visible cancel action cancels the in-flight service request without an error alert")
    func cancelImport() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        service.importImageHandler = { _ in
            try await Task.sleep(for: .seconds(60))
            return .empty
        }
        let model = StudioAppModel(service: service)
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("PXEStudio-cancel-\(UUID().uuidString).iso")

        model.importImage(at: url)
        try await waitUntil { service.importedURLs.count == 1 }
        #expect(model.isImporting)

        model.cancelImport()
        try await waitUntil { !model.isImporting }

        #expect(service.importedURLs == [url])
        #expect(model.presentedError == nil)
    }

    private func waitUntil(
        _ predicate: @escaping @MainActor () -> Bool
    ) async throws {
        for _ in 0..<200 {
            if predicate() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        Issue.record("Timed out waiting for the import state to change.")
    }

    private func testImage(name: String, sourceFilename: String) -> StudioBootImage {
        StudioBootImage(
            id: UUID(),
            name: name,
            release: "",
            family: .custom,
            architecture: "x86-64",
            sizeBytes: 1,
            readiness: .ready,
            secureBoot: false,
            checksum: String(repeating: "a", count: 64),
            importedAt: .now,
            sourceFilename: sourceFilename
        )
    }
}
