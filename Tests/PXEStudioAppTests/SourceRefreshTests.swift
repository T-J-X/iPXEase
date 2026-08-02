import Foundation
import PXECore
import PXEServiceKit
import Testing
@testable import PXEStudioApp

@Suite("Library source refresh", .serialized)
@MainActor
struct SourceRefreshTests {
    @Test("descriptor retry classification excludes logical helper failures")
    func descriptorRetryClassification() {
        let busy = ServiceErrorDTO(
            code: "busy",
            message: "The helper is busy.",
            retryAfterMilliseconds: 250
        )
        let unauthorized = ServiceErrorDTO(
            code: "authorizationRequired",
            message: "Authorization is required."
        )
        let definitiveDeadline = ServiceErrorDTO(
            code: "deadlineExceeded",
            message: "The daemon rejected the operation before commit."
        )
        let interrupted = NSError(
            domain: NSCocoaErrorDomain,
            code: CocoaError.Code.xpcConnectionInterrupted.rawValue
        )

        #expect(!ProductionStudioService.isIndeterminateDescriptorOutcome(busy))
        #expect(!ProductionStudioService.isIndeterminateDescriptorOutcome(unauthorized))
        #expect(!ProductionStudioService.isIndeterminateDescriptorOutcome(definitiveDeadline))
        #expect(ProductionStudioService.isIndeterminateDescriptorOutcome(interrupted))
        #expect(ProductionStudioService.isIndeterminateDescriptorOutcome(
            DaemonXPCContractError.deadlineExceeded
        ))
        #expect(!ProductionStudioService.isRetryableXPCTransportError(busy))
        #expect(!ProductionStudioService.isRetryableXPCTransportError(unauthorized))
    }

    @Test("passive helper-enabled failures retain the last listing without interrupting the user")
    func passiveEnabledHelperFailureIsNonmodal() async {
        let source = makeSource()
        let service = StudioServiceStub()
        service.librarySourceListingResults = [
            .success(StudioLibrarySourceListing(sources: [source], discoveredImages: [])),
            .failure(StudioServiceError.helperUnavailable),
        ]
        let model = StudioAppModel(service: service)
        model.helperStatus = .enabled

        await model.refreshLibrarySources()
        await model.refreshLibrarySources()

        #expect(model.librarySources.map(\.id) == [source.id])
        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure?.phase == .listing)
        #expect(model.librarySourceFailure?.isRetryable == true)
        #expect(model.presentedError == nil)
    }

    @Test("passive helper-disabled failures retain actionable approval recovery")
    func passiveDisabledHelperFailureExplainsRecovery() async {
        let service = StudioServiceStub()
        service.librarySourceListingResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = StudioAppModel(service: service)
        model.helperStatus = .notRegistered

        await model.refreshLibrarySources()

        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure?.recoverySuggestion.contains("approve") == true)
        #expect(model.presentedError == nil)
    }

    @Test("an explicit source refresh presents its failure")
    func explicitRefreshPresentsFailure() async {
        let service = StudioServiceStub()
        service.librarySourceListingResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = StudioAppModel(service: service)
        model.helperStatus = .enabled

        await model.refreshLibrarySources(presentsError: true)

        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure?.phase == .listing)
        #expect(model.presentedError?.contains("load library sources") == true)
    }

    @Test(
        "source scan failures retain source identity and specific recovery",
        arguments: [
            (LibrarySourceAvailability.staleBookmark, "Repair"),
            (LibrarySourceAvailability.permissionDenied, "read access"),
            (LibrarySourceAvailability.volumeMissing, "Reconnect"),
        ]
    )
    func scanFailureRecovery(availability: LibrarySourceAvailability, expectedRecovery: String) {
        let sourceID = UUID()
        let model = StudioAppModel(service: StudioServiceStub())
        model.recordLibrarySourceScanFailure(
            LibrarySourceScanResult(
                sourceID: sourceID,
                startedAt: .now,
                outcome: .failed,
                availability: availability,
                bookmarkWasStale: availability == .staleBookmark,
                errorCode: availability.rawValue,
                errorMessage: "Source scan failed"
            )
        )

        #expect(model.librarySourceFailure?.sourceID == sourceID)
        #expect(model.librarySourceFailure?.phase == .scanning)
        #expect(model.librarySourceFailure?.recoverySuggestion.contains(expectedRecovery) == true)
        #expect(model.librarySourcesAreStale)
        #expect(model.presentedError?.contains("Source scan failed") == true)
    }

    @Test("replacing a disabled source preserves its enabled state")
    func replacementPreservesEnabledState() async throws {
        var prior = makeSource()
        prior.isEnabled = false
        let service = StudioServiceStub()
        service.librarySourceUpsertResults = [
            .success(.init(sources: [prior], discoveredImages: [])),
        ]
        let model = authorizedModel(service: service)
        model.librarySources = [prior]
        let folder = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        model.upsertLibrarySource(from: folder, replacing: prior.id)
        await waitUntil { service.upsertedLibrarySources.count == 1 && !model.isScanningLibrarySource }

        #expect(service.upsertedLibrarySources.first?.id == prior.id)
        #expect(service.upsertedLibrarySources.first?.isEnabled == false)
        #expect(service.committedLibrarySourceScans.isEmpty)
    }

    @Test("adding an enabled source saves then scans it before completing")
    func addSourceScansSequentially() async throws {
        let service = StudioServiceStub()
        service.librarySourceUpsertResults = [
            .success(.init(sources: [], discoveredImages: [])),
        ]
        service.librarySourceScanCommitResults = [
            .success(.init(sources: [], discoveredImages: [])),
        ]
        let model = authorizedModel(service: service)
        let folder = try makeTemporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }

        model.upsertLibrarySource(from: folder)
        await waitUntil {
            service.upsertedLibrarySources.count == 1
                && service.committedLibrarySourceScans.count == 1
                && !model.isScanningLibrarySource
        }

        #expect(service.upsertedLibrarySources.first?.isEnabled == true)
        #expect(service.committedLibrarySourceScans.first?.sourceID == service.upsertedLibrarySources.first?.id)
    }

    @Test("verifying a discovered ISO refreshes its canonical identity without importing it")
    func reconciliationRefreshesIdentity() async {
        var source = makeSource()
        source.revision = 4
        let observedAt = Date(timeIntervalSince1970: 1_786_000_000)
        let coreObservation = DiscoveredLibraryImage(
            id: UUID(),
            sourceID: source.id,
            relativePath: "linux/install.iso",
            filename: "install.iso",
            byteCount: 4_096,
            modificationDate: observedAt,
            discoveredAt: observedAt,
            lastSeenAt: observedAt
        )
        let observation = StudioDiscoveredLibraryImage(
            core: coreObservation,
            sourceName: source.name
        )
        let canonicalImageID = UUID()
        let locationID = UUID()
        let verifiedAt = observedAt.addingTimeInterval(10)
        let identity = LibrarySourceObservationIdentity(
            state: .attached,
            observationFingerprintSHA256: coreObservation.observationFingerprintSHA256,
            contentSHA256: String(repeating: "a", count: 64),
            verifiedByteCount: coreObservation.byteCount,
            verifiedAt: verifiedAt,
            canonicalImageID: canonicalImageID,
            imageLocationID: locationID
        )
        var refreshedCore = coreObservation
        refreshedCore.identity = identity
        var refreshedSource = source
        refreshedSource.revision = 5

        let service = StudioServiceStub()
        service.librarySourceReconciliationResults = [.success(.init(
            commandID: UUID(),
            sourceID: source.id,
            observationID: observation.id,
            sourceRevision: refreshedSource.revision,
            observationFingerprintSHA256: identity.observationFingerprintSHA256,
            contentSHA256: identity.contentSHA256,
            verifiedByteCount: identity.verifiedByteCount,
            verifiedAt: verifiedAt,
            disposition: .attached,
            canonicalImageID: canonicalImageID,
            imageLocationID: locationID,
            catalogRevision: 2
        ))]
        service.librarySourceListingResults = [.success(.init(
            sources: [refreshedSource],
            discoveredImages: [StudioDiscoveredLibraryImage(
                core: refreshedCore,
                sourceName: refreshedSource.name
            )]
        ))]
        let model = authorizedModel(service: service)
        model.librarySources = [source]
        model.discoveredLibraryImages = [observation]

        model.reconcileLibrarySourceObservation(observation.id)
        await waitUntil {
            service.reconciledLibrarySourceObservations.count == 1
                && !model.isScanningLibrarySource
        }

        #expect(service.reconciledLibrarySourceObservations.first?.source.id == source.id)
        #expect(service.reconciledLibrarySourceObservations.first?.observation.id == observation.id)
        #expect(model.discoveredLibraryImages.first?.identity?.state == .attached)
        #expect(model.librarySources.first?.revision == refreshedSource.revision)
    }

    @Test("a committed reconciliation remains successful when its follow-up refresh fails")
    func reconciliationRefreshFailureRetainsAuthoritativeResult() async {
        var source = makeSource()
        source.revision = 8
        let observedAt = Date(timeIntervalSince1970: 1_786_100_000)
        let coreObservation = DiscoveredLibraryImage(
            id: UUID(),
            sourceID: source.id,
            relativePath: "recovery.iso",
            filename: "recovery.iso",
            byteCount: 8_192,
            modificationDate: observedAt,
            discoveredAt: observedAt,
            lastSeenAt: observedAt
        )
        let observation = StudioDiscoveredLibraryImage(
            core: coreObservation,
            sourceName: source.name
        )
        let verifiedAt = observedAt.addingTimeInterval(12)
        let result = LibrarySourceObservationReconciliationResult(
            commandID: UUID(),
            sourceID: source.id,
            observationID: observation.id,
            sourceRevision: source.revision + 1,
            observationFingerprintSHA256: coreObservation.observationFingerprintSHA256,
            contentSHA256: String(repeating: "b", count: 64),
            verifiedByteCount: coreObservation.byteCount,
            verifiedAt: verifiedAt,
            disposition: .verifiedUnmatched,
            catalogRevision: 3
        )
        let service = StudioServiceStub()
        service.librarySourceReconciliationResults = [.success(result)]
        service.librarySourceListingResults = [.failure(StudioServiceError.helperUnavailable)]
        let model = authorizedModel(service: service)
        model.librarySources = [source]
        model.discoveredLibraryImages = [observation]

        model.reconcileLibrarySourceObservation(observation.id)
        await waitUntil {
            service.reconciledLibrarySourceObservations.count == 1
                && !model.isScanningLibrarySource
        }

        #expect(model.discoveredLibraryImages.first?.identity == result.identity)
        #expect(model.librarySources.first?.revision == result.sourceRevision)
        #expect(model.librarySourcesAreStale)
        #expect(model.librarySourceFailure?.phase == .listing)
        #expect(model.librarySourceFailure?.message.contains("identity was verified") == true)
        #expect(model.presentedError == nil)
    }

    private func makeSource() -> StudioLibrarySource {
        let bookmark = Data("bookmark".utf8)
        return StudioLibrarySource(
            name: "Install Media",
            isEnabled: true,
            bookmarkData: bookmark,
            bookmarkSHA256: LibrarySource.digest(bookmark),
            folderDisplayHint: "Install Media"
        )
    }

    private func authorizedModel(service: StudioServiceStub) -> StudioAppModel {
        var snapshot = StudioSnapshot.empty
        snapshot.connectionState = .available
        snapshot.generatedAt = Date()
        service.initialSnapshot = snapshot
        let model = StudioAppModel(service: service)
        model.helperStatus = .enabled
        model.hasManagementOwner = true
        return model
    }

    private func makeTemporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("pxe-source-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }

    private func waitUntil(
        timeout: Duration = .seconds(3),
        condition: @escaping @MainActor () -> Bool
    ) async {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !condition() {
            guard clock.now < deadline else {
                Issue.record("Timed out waiting for library-source operation")
                return
            }
            await Task.yield()
        }
    }
}
