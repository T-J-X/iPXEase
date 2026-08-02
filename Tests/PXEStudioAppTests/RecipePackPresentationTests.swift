import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Recipe-pack presentation", .serialized)
@MainActor
struct RecipePackPresentationTests {
    @Test("listing failures stay inline so Settings remains usable")
    func inlineListingFailure() async {
        let service = StudioServiceStub()
        service.recipePackListingResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = StudioAppModel(service: service)

        await model.refreshRecipePacks()

        #expect(model.recipePackFailure?.contains("helper") == true)
        #expect(model.presentedError == nil)
    }

    @Test("listing and lifecycle actions preserve optimistic revisions")
    func lifecycleActions() async throws {
        let service = StudioServiceStub()
        let installed = makeRecord(state: .installed, version: "2.0.0")
        let active = makeRecord(state: .active, version: "1.0.0")
        service.recipePackListingResults = [.success(.init(revision: 8, records: [active, installed]))]
        let model = authorizedModel(service: service)

        await model.refreshRecipePacks()
        #expect(model.recipePackListing.revision == 8)
        #expect(model.recipePackListing.active?.id == active.id)

        service.recipePackMutationResults = [
            .success(.init(commandID: UUID(), listing: .init(revision: 9, records: [
                makeRecord(state: .previous, version: "1.0.0"),
                makeRecord(state: .active, version: "2.0.0"),
            ]))),
            .success(.init(commandID: UUID(), listing: .init(revision: 10, records: [
                active,
                installed,
            ]))),
            .success(.init(commandID: UUID(), listing: .init(revision: 11, records: [active]))),
        ]

        model.activateRecipePack(installed)
        try await waitUntil { service.recipePackActivationCalls.count == 1 && !model.isPerformingCommand }
        #expect(service.recipePackActivationCalls[0].expectedRevision == 8)
        #expect(model.recipePackListing.revision == 9)

        model.rollbackRecipePack()
        try await waitUntil { service.recipePackRollbackCalls.count == 1 && !model.isPerformingCommand }
        #expect(service.recipePackRollbackCalls[0].expectedRevision == 9)
        #expect(model.recipePackListing.revision == 10)

        model.removeRecipePack(installed)
        try await waitUntil { service.recipePackRemovalCalls.count == 1 && !model.isPerformingCommand }
        #expect(service.recipePackRemovalCalls[0].expectedRevision == 10)
        #expect(model.recipePackListing.revision == 11)
    }

    @Test("file import decodes a bounded archive and requests verified activation")
    func fileImport() async throws {
        let service = StudioServiceStub()
        let model = authorizedModel(service: service)
        model.recipePackListing = .init(revision: 12, records: [])
        let archive = RecipePackArchive(
            canonicalManifest: Data("{}".utf8),
            manifestSHA256: String(repeating: "0", count: 64),
            signatureAlgorithm: .ed25519,
            keyID: "publisher-key",
            signature: Data(repeating: 4, count: 64)
        )
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-recipe-ui-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("verified.pxerecipepack")
        try JSONEncoder().encode(archive).write(to: url, options: .atomic)
        service.recipePackMutationResults = [
            .success(.init(commandID: UUID(), listing: .init(revision: 13)))
        ]

        model.installRecipePack(from: url)
        try await waitUntil { service.recipePackInstallCalls.count == 1 && !model.isPerformingCommand }

        #expect(service.recipePackInstallCalls[0].archive == archive)
        #expect(service.recipePackInstallCalls[0].activateAfterInstall)
        #expect(service.recipePackInstallCalls[0].expectedRevision == 12)
        #expect(model.recipePackListing.revision == 13)
    }

    private func makeRecord(state: RecipePackLifecycleState, version: String) -> RecipePackRecord {
        RecipePackRecord(
            packID: "org.pxestudio.core",
            version: SemanticVersion(version)!,
            manifestSHA256: String(repeating: "a", count: 64),
            publisherID: "org.pxestudio",
            provenance: "PXE Studio",
            trustPolicy: .bundledApplicationSeal,
            signatureAlgorithm: .applicationBundleSeal,
            keyID: "application-bundle",
            state: state,
            recipeCount: 4,
            supportAssetCount: 0,
            supportAssetBytes: 0,
            releaseNotes: "Verified boot recipes.",
            installedAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
    }

    private func authorizedModel(service: StudioServiceStub) -> StudioAppModel {
        let observedAt = Date(timeIntervalSince1970: 10_000)
        var snapshot = StudioSnapshot.empty
        snapshot.connectionState = .available
        snapshot.generatedAt = observedAt
        snapshot.staleAfter = 30
        service.initialSnapshot = snapshot
        let model = StudioAppModel(
            service: service,
            currentDate: { observedAt.addingTimeInterval(1) }
        )
        model.helperStatus = .enabled
        model.hasManagementOwner = true
        return model
    }

    private func waitUntil(
        timeout: Duration = .seconds(2),
        condition: @escaping @MainActor () -> Bool
    ) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for the model action")
                return
            }
            await Task.yield()
        }
    }
}
