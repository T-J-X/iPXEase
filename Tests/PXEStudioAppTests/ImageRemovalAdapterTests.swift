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
        let warning = try #require(snapshot.activity.first)
        #expect(warning.title == "Removal recorded in the catalog")
        #expect(warning.category == .removalNotice)
        #expect(warning.detail.contains("was pending"))
        #expect(!warning.detail.contains(response.auditResult.message))
        #expect(warning.accessibilityHint.contains("only during this app session"))
    }

    @Test("the committed removal warning survives a failed refresh and a repeated response")
    func committedBeforeFetch() async throws {
        enum FetchError: Error { case unavailable }
        let operationID = UUID()
        let response = ImageRemovalResponse(commandID: operationID, auditResult: .init(
            operationID: operationID, imageID: UUID(), removedTargets: [
                .init(target: .managedImageLocation(UUID()), ownership: .pxeStudioManaged,
                      exactPath: "/fixture/source.iso", exists: true)
            ], catalogRevision: 8, cleanupPending: true, message: "Private audit text."
        ))
        let service = ProductionStudioService()
        do {
            _ = try await service.applyImageRemovalResponse(response) { throw FetchError.unavailable }
            Issue.record("The fetch error was lost.")
        } catch FetchError.unavailable {}
        let warning = try #require(service.initialSnapshot.activity.first)
        #expect(warning.title == "Managed copy removed from the catalog")
        #expect(warning.category == .removalNotice)
        #expect(!warning.accessibilityValue.contains("source.iso"))
        #expect(!warning.accessibilityValue.contains(response.auditResult.message))
        let refreshed = try await service.applyImageRemovalResponse(response) { ServiceSnapshot(revision: 9) }
        #expect(refreshed.activity == [warning])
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

@Suite("Image removal in service activity")
@MainActor
struct ImageRemovalOperationActivityTests {
    @Test("durable operation details do not repeat a private removal path")
    func privateOperationDetails() throws {
        let service = ProductionStudioService()
        let time = Date(timeIntervalSince1970: 50_000)
        for (index, kind) in [CatalogOperationKind.removeImage, .scanSource].enumerated() {
            let operation = CatalogOperation(
                kind: kind, phase: .awaitingAction, requestedAt: time, updatedAt: time,
                message: kind == .removeImage ? "Review /fixture/private.iso" : "Check folder access."
            )
            try operation.validateForPersistence()
            service.ingestServiceEventForTesting(ServiceEvent(
                sequence: UInt64(index + 1), timestamp: time, payload: .operationChanged(operation)
            ))
        }
        let events = service.presentAndStore(ServiceSnapshot(updatedAt: time), now: time).activity
        #expect(events.count == 2)
        #expect(events.first?.detail == "Check folder access.")
        #expect(events.last?.detail == "Check Operations for removal status.")
        #expect(!events.contains { $0.accessibilityValue.contains("private.iso") })
    }
}

@Suite("In-process image-removal activity")
@MainActor
struct InProcessImageRemovalActivityTests {
    private enum FixtureError: Error { case unavailable }

    private func makeService() -> InProcessStudioService {
        InProcessStudioService(baseRoot: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    }

    private func removal(copyOnly: Bool = false, pending: Bool = true) -> ImageRemovalResponse {
        let operationID = UUID()
        var targets = [ResolvedImageRemovalTarget(
            target: .managedImageLocation(UUID()), ownership: .pxeStudioManaged,
            exactPath: "/fixture/private-source.iso", exists: true
        )]
        if !copyOnly {
            targets.append(.init(target: .catalogRecord, ownership: .metadata, exists: true))
        }
        return ImageRemovalResponse(commandID: operationID, auditResult: ImageRemovalAuditResult(
            operationID: operationID, imageID: UUID(), removedTargets: targets, catalogRevision: 8,
            cleanupPending: pending, message: "Private diagnostic text from the fixture."
        ))
    }

    @Test("pending work is historical, scoped to the removed target and safe to copy")
    func scopedWarning() async throws {
        let service = makeService()
        let complete = try await service.applyImageRemovalResponse(removal(pending: false)) {
            service.initialSnapshot
        }
        #expect(complete.activity.isEmpty)
        for copyOnly in [true, false] {
            let response = removal(copyOnly: copyOnly)
            let snapshot = try await service.applyImageRemovalResponse(response) { service.initialSnapshot }
            let warning = try #require(snapshot.activity.first)
            #expect(warning.id == response.operationID)
            #expect(warning.level == .warning)
            #expect(warning.category == .removalNotice)
            #expect(warning.accessibilityHint.contains("only during this app session"))
            #expect(warning.title == (copyOnly ? "Managed copy removed from the catalog" : "Image removed from the catalog"))
            #expect(warning.detail.contains("was pending"))
            #expect(!warning.detail.contains("private-source.iso"))
            #expect(!warning.detail.contains(response.auditResult.message))
        }
    }

    @Test("a committed warning survives a failed refresh and duplicate delivery")
    func committedBeforeRefresh() async throws {
        let service = makeService()
        let response = removal(copyOnly: true)
        do {
            _ = try await service.applyImageRemovalResponse(response) {
                #expect(service.initialSnapshot.activity.first?.id == response.operationID)
                throw FixtureError.unavailable
            }
            Issue.record("The refresh error was lost.")
        } catch FixtureError.unavailable {}
        let original = try #require(service.initialSnapshot.activity.first)
        let retry = try await service.applyImageRemovalResponse(response) { service.initialSnapshot }
        #expect(retry.activity == [original])
    }

    @Test("advisory replay and its reset leave bounded local removal history intact")
    func replayBoundAndReset() async throws {
        let service = makeService()
        for _ in 0..<20 {
            _ = try await service.applyImageRemovalResponse(removal()) { service.initialSnapshot }
        }
        let warnings = service.initialSnapshot.activity
        #expect(warnings.count == 16)
        let newest = try #require(warnings.first)
        let journal = UUID()
        let maximum = StudioGemmaAdvisoryHistoryReplay.maximumActivityEvents
        let events = (1...maximum).map { sequence in
            ServiceEvent(
                sequence: UInt64(sequence), timestamp: Date(timeIntervalSince1970: Double(sequence)),
                payload: .gemmaAdvisoryAudit(GemmaAdvisoryAuditEvent(
                    id: sequence == maximum ? newest.id : UUID(),
                    attemptID: UUID(), subject: .image(imageID: UUID()), operation: .evidenceClassification,
                    outcome: .disabled, executionDisposition: .modelNotInvoked,
                    authorityDisposition: .deterministicEvidenceOnly, reviewRequirement: .notApplicable
                ))
            )
        }
        try await service.synchronizeGemmaAdvisoryHistory { request in
            let start = Int(request.cursor?.afterSequence ?? 0)
            let page = Array(events.dropFirst(start).prefix(request.limit))
            let end = start + page.count
            return ServiceEventPage(
                journalID: journal, events: page, cursor: .init(journalID: journal, afterSequence: UInt64(end)),
                oldestAvailableSequence: 1, latestSequence: UInt64(events.count), hasMore: end < events.count
            )
        }
        let merged = service.initialSnapshot.activity
        #expect(merged.count == maximum)
        #expect(Set(merged.map(\.id)).count == maximum)
        #expect(merged.filter { $0.category == .removalNotice } == warnings)
        #expect(merged.last?.category == .onDeviceAssistance)

        let replacement = UUID()
        let initial = try #require(events.first)
        try await service.synchronizeGemmaAdvisoryHistory { _ in
            ServiceEventPage(
                journalID: replacement, events: [initial], cursor: .init(journalID: replacement, afterSequence: 1),
                oldestAvailableSequence: 1, latestSequence: 1, hasMore: false, discontinuity: .journalReset
            )
        }
        #expect(service.initialSnapshot.activity.count == warnings.count + 1)
        #expect(service.initialSnapshot.activity.filter { $0.category == .removalNotice } == warnings)
        await service.synchronizeGemmaAdvisoryHistoryFailSoft { _ in throw FixtureError.unavailable }
        #expect(service.initialSnapshot.activity == warnings)
    }
}
