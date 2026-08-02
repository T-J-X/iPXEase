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

    @Test("preflight adapter retains the exact managed-copy consequence")
    func managedCopyConsequenceAdapter() {
        let imageID = UUID(uuidString: "89000000-0000-0000-0000-000000000001")!
        let primary = ImageLocationDisclosure(
            id: UUID(uuidString: "89000000-0000-0000-0000-000000000002")!,
            canonicalImageID: imageID,
            ownership: .managed,
            storedFilename: "primary.iso",
            availability: .available,
            isPrimary: true,
            createdAt: Date(timeIntervalSince1970: 48_000)
        )
        let affected = ImageLocationDisclosure(
            id: UUID(uuidString: "89000000-0000-0000-0000-000000000003")!,
            canonicalImageID: imageID,
            ownership: .managed,
            storedFilename: "secondary.iso",
            availability: .available,
            isPrimary: false,
            createdAt: Date(timeIntervalSince1970: 48_001)
        )
        let consequence = ManagedCopyRemovalConsequence(
            canonicalDisplayName: "Ubuntu Rescue",
            affectedLocation: affected,
            remainingLocations: [primary],
            reclaimedByteCount: 2_147_483_648
        )
        let core = ImageRemovalPreflight(
            imageID: imageID,
            catalogRevision: 11,
            resolvedTargets: [
                ResolvedImageRemovalTarget(
                    target: .managedImageLocation(affected.id),
                    ownership: .pxeStudioManaged,
                    exactPath: "/Library/Images/secondary.iso",
                    exists: true
                )
            ],
            blockers: [],
            managedCopyConsequence: consequence,
            confirmationToken: UUID(),
            expiresAt: Date(timeIntervalSince1970: 50_300)
        )

        let adapted = StudioImageRemovalPreflight(core: core)

        #expect(adapted.managedCopyConsequence == consequence)
        #expect(adapted.canExecute)
    }
}
