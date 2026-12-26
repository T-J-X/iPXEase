import Foundation
import PXECore
import Testing
@testable import PXEStudioApp

@MainActor
@Suite("ISO import experience")
struct StudioISOImportExperienceTests {
    enum CancellationTransport: CaseIterable, Sendable {
        case swift, service

        var error: any Error {
            switch self {
            case .swift: CancellationError()
            case .service: ServiceErrorDTO(code: "cancelled", message: "The operation was cancelled.")
            }
        }
    }

    @Test("current progress excludes retained same-name jobs and ambiguous admissions")
    func progressMatchesOnlyCurrentFile() {
        let admittedAt = Date(timeIntervalSince1970: 10_000)
        let current = job(startedAt: admittedAt, phase: .copying)
        let retained = job(startedAt: admittedAt.addingTimeInterval(-1), phase: .copying)
        var differentFile = current
        differentFile.id = UUID()
        differentFile.sourceFilename = "another.iso"
        var completed = current
        completed.id = UUID()
        completed.state = .succeeded
        completed.completedAt = admittedAt.addingTimeInterval(1)

        #expect(StudioISOImportPresentation.activeJob(
            in: [retained, differentFile, completed, current],
            filename: "installer.iso", startedAfter: admittedAt
        )?.id == current.id)
        #expect(StudioISOImportPresentation.activeJob(
            in: [retained, completed], filename: "installer.iso", startedAfter: admittedAt
        ) == nil)
        var ambiguous = current
        ambiguous.id = UUID()
        #expect(StudioISOImportPresentation.activeJob(
            in: [current, ambiguous], filename: "installer.iso", startedAfter: admittedAt
        ) == nil)
        #expect(StudioISOImportPresentation.activeJob(
            in: [current], filename: "installer.iso", startedAfter: nil
        ) == nil)
    }

    @Test("a completed copy never presents inspection or finalization as 100 percent imported",
          arguments: ImportPhase.allCases.filter { $0 != .copying })
    func copyProgressIsNotWholeImportProgress(_ phase: ImportPhase) {
        let observation = job(startedAt: .now, phase: phase, copied: 100, total: 100)
        #expect(StudioISOImportPresentation.copyFraction(for: observation) == nil)
    }

    @Test("copy progress uses actual bytes and rejects invalid totals")
    func copyProgressUsesBytes() {
        var observation = job(startedAt: .now, phase: .copying, copied: 25, total: 100)
        observation.progress = 0.99
        #expect(StudioISOImportPresentation.copyFraction(for: observation) == 0.25)
        observation.totalBytes = 0
        #expect(StudioISOImportPresentation.copyFraction(for: observation) == nil)
        observation.totalBytes = 20
        #expect(StudioISOImportPresentation.copyFraction(for: observation) == nil)
    }

    @Test("cancellation stays visible until the service finishes and is quiet for both error transports",
          arguments: CancellationTransport.allCases)
    func cancellationWaitsForCompletion(_ transport: CancellationTransport) async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var pending: CheckedContinuation<StudioSnapshot, any Error>?
        service.importImageHandler = { _ in
            try await withCheckedThrowingContinuation { pending = $0 }
        }
        let model = StudioAppModel(service: service)
        defer {
            model.cancelImport()
            pending?.resume(throwing: CancellationError())
        }
        let source = URL(fileURLWithPath: "/tmp/installer.iso")
        model.importImage(at: source)
        try await waitUntil { pending != nil }
        #expect(model.importCurrentFileStartedAt != nil)

        model.cancelImport()
        model.cancelImport()
        #expect(model.isCancellingImport)
        #expect(model.isImporting)
        #expect(model.importBatchCurrentFilename == source.lastPathComponent)
        let response = try #require(pending)
        pending = nil
        response.resume(throwing: transport.error)
        try await waitUntil { !model.isImporting }

        #expect(!model.isCancellingImport)
        #expect(model.importCurrentFileStartedAt == nil)
        #expect(model.importBatchTotal == 0)
        #expect(model.presentedError == nil)
        #expect(model.operations.history.first?.outcome == .cancelled)
        #expect(service.importedURLs == [source])
        model.cancelImport()
        #expect(!model.isCancellingImport)
    }

    @Test("cancelling a later file keeps committed images and never starts the remaining queue")
    func partialBatchCancellationPreservesCommittedImages() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let committed = image()
        var imported = service.initialSnapshot
        imported.images = [committed]
        imported.revision = 1
        var pending: CheckedContinuation<StudioSnapshot, any Error>?
        service.importImageHandler = { _ in
            if service.importedURLs.count == 1 { return imported }
            return try await withCheckedThrowingContinuation { pending = $0 }
        }
        let model = StudioAppModel(service: service)
        defer {
            model.cancelImport()
            pending?.resume(throwing: CancellationError())
        }
        let sources = ["first.iso", "second.iso", "third.iso"].map {
            URL(fileURLWithPath: "/tmp/\($0)")
        }
        model.importImages(at: sources)
        try await waitUntil { pending != nil }
        #expect(model.importBatchCompleted == 1)
        #expect(model.selectedImageIDs == [committed.id])
        model.cancelImport()
        let response = try #require(pending)
        pending = nil
        response.resume(throwing: ServiceErrorDTO(code: "cancelled", message: "The operation was cancelled."))
        try await waitUntil { !model.isImporting }

        #expect(model.snapshot.images == [committed])
        #expect(model.selectedImageIDs == [committed.id])
        #expect(service.importedURLs == Array(sources.prefix(2)))
        #expect(model.presentedError == nil)
    }

    @Test("a newer heartbeat does not erase a successful import or restore a removed image",
          arguments: [true, false])
    func importCompletionSurvivesNewerObservation(_ imageStillExists: Bool) async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var committed = image()
        committed.sourceFilename = "installer.iso"
        var responseSnapshot = service.initialSnapshot
        responseSnapshot.images = [committed]
        responseSnapshot.revision = 1
        var pending: CheckedContinuation<StudioSnapshot, any Error>?
        service.importImageHandler = { _ in
            guard service.importedURLs.count == 1 else {
                throw ServiceErrorDTO(code: "importFailed", message: "The second ISO was rejected.")
            }
            return try await withCheckedThrowingContinuation { pending = $0 }
        }
        let model = StudioAppModel(service: service)
        defer {
            model.cancelImport()
            pending?.resume(throwing: CancellationError())
        }
        model.importImages(at: ["installer.iso", "rejected.iso"].map { URL(fileURLWithPath: "/tmp/\($0)") })
        try await waitUntil { pending != nil }
        var newerObservation = responseSnapshot
        newerObservation.revision = 2
        newerObservation.images = imageStillExists ? [committed] : []
        #expect(model.applySnapshot(newerObservation))
        let response = try #require(pending)
        pending = nil
        response.resume(returning: responseSnapshot)
        try await waitUntil { !model.isImporting }

        #expect(model.snapshot.revision == 2)
        #expect(model.snapshot.images == newerObservation.images)
        let expectedSelection: Set<UUID> = imageStillExists ? [committed.id] : []
        #expect(model.selectedImageIDs == expectedSelection)
        #expect(model.presentedError?.contains("1 ISO imported;") == true)
        #expect(model.presentedError?.contains("The second ISO was rejected") == true)
        #expect(service.importedURLs.count == 2)
    }

    @Test("cancellation does not hide a failed managed-file cleanup")
    func cancellationPreservesCleanupFailure() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        var pending: CheckedContinuation<StudioSnapshot, any Error>?
        service.importImageHandler = { _ in
            try await withCheckedThrowingContinuation { pending = $0 }
        }
        let model = StudioAppModel(service: service)
        defer {
            model.cancelImport()
            pending?.resume(throwing: CancellationError())
        }
        model.importImages(at: ["first.iso", "second.iso"].map { URL(fileURLWithPath: "/tmp/\($0)") })
        try await waitUntil { pending != nil }
        model.cancelImport()
        let response = try #require(pending)
        pending = nil
        response.resume(throwing: ServiceErrorDTO(code: "commandFailed", message: "Managed-file cleanup could not be confirmed."))
        try await waitUntil { !model.isImporting }

        #expect(model.presentedError?.contains("Managed-file cleanup could not be confirmed") == true)
        #expect(service.importedURLs.count == 1)
        if case .failed(let message) = model.operations.history.first?.outcome {
            #expect(message.contains("cleanup could not be confirmed"))
        } else {
            Issue.record("A genuine cleanup failure must remain a failed operation.")
        }
    }

    @Test("a stale service observation suppresses retained per-file progress")
    func staleProgressIsNotLive() async throws {
        let service = StudioServiceStub()
        service.requiresEnabledHelper = false
        let now = Date(timeIntervalSince1970: 10_000)
        service.initialSnapshot.connectionState = .available
        service.initialSnapshot.generatedAt = now
        service.initialSnapshot.staleAfter = 15
        var pending: CheckedContinuation<StudioSnapshot, any Error>?
        service.importImageHandler = { _ in
            try await withCheckedThrowingContinuation { pending = $0 }
        }
        let model = StudioAppModel(service: service, currentDate: { now })
        defer {
            model.cancelImport()
            pending?.resume(throwing: CancellationError())
        }
        model.importImage(at: URL(fileURLWithPath: "/tmp/installer.iso"))
        try await waitUntil { pending != nil }
        let observed = job(startedAt: now, phase: .copying)
        model.snapshot.importJobs = [observed]
        #expect(model.currentImportJob?.id == observed.id)
        model.snapshot.generatedAt = now.addingTimeInterval(-16)
        #expect(model.currentImportJob == nil)
        model.snapshot.generatedAt = now
        model.snapshot.connectionState = .unavailable
        #expect(model.currentImportJob == nil)
        model.cancelImport()
        let response = try #require(pending)
        pending = nil
        response.resume(throwing: CancellationError())
        try await waitUntil { !model.isImporting }
    }

    private func waitUntil(_ predicate: @escaping @MainActor () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(2))
        while !predicate() {
            guard ContinuousClock.now < deadline else { throw ImportWaitTimeout() }
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func job(startedAt: Date, phase: ImportPhase, copied: Int64 = 25, total: Int64 = 100) -> ImportJob {
        ImportJob(sourceFilename: "installer.iso", startedAt: startedAt,
                  state: .running, phase: phase, bytesCopied: copied, totalBytes: total)
    }

    private func image() -> StudioBootImage {
        StudioBootImage(id: UUID(), name: "Imported ISO", release: "", family: .custom,
                        architecture: "x86-64", sizeBytes: 1, readiness: .actionRequired,
                        secureBoot: false, checksum: String(repeating: "a", count: 64),
                        importedAt: .now, sourceFilename: "first.iso")
    }

    private struct ImportWaitTimeout: Error {}
}
