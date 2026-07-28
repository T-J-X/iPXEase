import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@Suite("Production image-removal adapter")
@MainActor
struct ImageRemovalAdapterTests {
    @Test("missing fresh snapshot triggers refresh and exposes cleanup-pending state")
    func refreshFallbackAndCleanupPending() async throws {
        let operationID = UUID()
        let response = ImageRemovalResponse(
            commandID: operationID,
            auditResult: ImageRemovalAuditResult(
                operationID: operationID,
                imageID: UUID(),
                removedTargets: [],
                catalogRevision: 8,
                cleanupPending: true,
                message: "Catalog removal committed; managed cleanup remains pending."
            ),
            snapshot: nil
        )
        let service = ProductionStudioService()
        var refreshCount = 0

        let snapshot = try await service.applyImageRemovalResponse(response) {
            refreshCount += 1
            return ServiceSnapshot(revision: 8)
        }

        #expect(refreshCount == 1)
        #expect(snapshot.images.isEmpty)
        #expect(snapshot.activity.first?.id == operationID)
        #expect(snapshot.activity.first?.level == .warning)
        #expect(snapshot.activity.first?.title == "Image removed; cleanup pending")
        #expect(snapshot.activity.first?.detail == response.auditResult.message)
    }

    @Test("embedded fresh snapshot avoids a second refresh")
    func embeddedSnapshotWins() async throws {
        let operationID = UUID()
        let response = ImageRemovalResponse(
            commandID: operationID,
            auditResult: ImageRemovalAuditResult(
                operationID: operationID,
                imageID: UUID(),
                removedTargets: [],
                catalogRevision: 9,
                cleanupPending: false,
                message: "Image removed."
            ),
            snapshot: ServiceSnapshot(revision: 9)
        )
        let service = ProductionStudioService()
        var refreshCount = 0

        let snapshot = try await service.applyImageRemovalResponse(response) {
            refreshCount += 1
            return ServiceSnapshot(revision: 10)
        }

        #expect(refreshCount == 0)
        #expect(snapshot.images.isEmpty)
        #expect(snapshot.activity.isEmpty)
    }
}
