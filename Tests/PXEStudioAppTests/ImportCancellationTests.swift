import Foundation
import Testing
@testable import PXEStudioApp

@Suite("Import cancellation")
@MainActor
struct ImportCancellationTests {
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
}
