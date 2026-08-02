import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Library organization")
@MainActor
struct LibraryOrganizationTests {
    @Test("bulk organization preserves selection and exposes every target outcome")
    func bulkOrganizationPreservesSelection() async throws {
        let firstID = UUID()
        let secondID = UUID()
        let observedAt = Date(timeIntervalSince1970: 10_000)
        var initial = StudioSnapshot.empty
        initial.connectionState = .available
        initial.generatedAt = observedAt
        initial.staleAfter = 30
        initial.images = [image(id: firstID, name: "Ubuntu"), image(id: secondID, name: "Fedora")]
        let category = ImageCategory(name: "Lab")
        let tag = ImageTag(name: "UEFI")
        let request = ImageMetadataBulkRequest(
            imageIDs: [firstID, secondID],
            categoryMode: .add,
            categoryIDs: [category.id],
            tagMode: .replace,
            tagIDs: [tag.id]
        )
        let result = ImageMetadataBulkResult(
            commandID: UUID(),
            catalogRevision: 14,
            outcomes: [
                .init(imageID: firstID, status: .succeeded, categoryCount: 1, tagCount: 1),
                .init(imageID: secondID, status: .failed, message: "Image unavailable"),
            ]
        )
        let taxonomy = StudioLibraryTaxonomy(
            categories: [category],
            tags: [tag],
            categoryMemberships: [.init(imageID: firstID, categoryID: category.id)],
            tagMemberships: [.init(imageID: firstID, tagID: tag.id)]
        )
        let service = StudioServiceStub()
        service.initialSnapshot = initial
        service.bulkMetadataResults = [.success(result)]
        service.libraryTaxonomyResults = [.success(taxonomy)]
        let model = StudioAppModel(
            service: service,
            currentDate: { observedAt.addingTimeInterval(1) }
        )
        model.helperStatus = .enabled
        model.hasManagementOwner = true
        model.selectedImageIDs = [firstID, secondID]

        model.applyImageMetadataBulk(request)
        await waitForOrganizationCommand(model)

        #expect(service.bulkMetadataCalls == [request])
        #expect(model.bulkImageMetadataResult == result)
        #expect(model.selectedImageIDs == Set([firstID, secondID]))
        #expect(model.categoryIDs(for: firstID) == Set([category.id]))
        #expect(model.tagIDs(for: firstID) == Set([tag.id]))
    }
}

@MainActor
private func waitForOrganizationCommand(_ model: StudioAppModel) async {
    for _ in 0..<200 where model.isPerformingCommand {
        await Task.yield()
    }
}

private func image(id: UUID, name: String) -> StudioBootImage {
    StudioBootImage(
        id: id,
        name: name,
        release: "24.04",
        family: .ubuntu,
        architecture: "x86_64",
        sizeBytes: 1_024,
        readiness: .ready,
        secureBoot: false,
        checksum: String(repeating: "a", count: 64),
        importedAt: Date(timeIntervalSince1970: 1_700_000_000)
    )
}
